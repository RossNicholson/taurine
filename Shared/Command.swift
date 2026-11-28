import Foundation

/// Something Taurine is asked to do from outside the panel: a taurine:// link,
/// the `taurine` command line tool or a Shortcut. Shared by the app and the tool.
///
///     taurine://on                     the default length (Settings)
///     taurine://on?for=90m             also 2h, 1h30m, 45 (minutes), forever
///     taurine://until?time=18:30       also 6pm, 6:30pm
///     taurine://off
///     taurine://toggle
///     taurine://hold?pid=123&label=make    awake until that process ends
///     taurine://release?pid=123
///     taurine://trigger?do=add&kind=command&value=claude   (see TriggerChange)
enum Command: Equatable, Sendable {
    /// nil length: the default from Settings
    case on(Length?)
    case until(hour: Int, minute: Int)
    case off
    case toggle
    case hold(pid: Int32, label: String)
    case release(pid: Int32)
    case trigger(TriggerChange)

    static let scheme = "taurine"
    static let appBundleID = "com.rossnicholson.Taurine"

    // MARK: - URLs

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        // taurine://on and taurine:on both work. Read the verb from the text itself:
        // Foundation splits a link without "//" differently between macOS versions.
        var rest = Substring(url.absoluteString)
        rest = rest.dropFirst((url.scheme ?? "").count + 1).drop { $0 == "/" }
        let verb = String(rest.prefix { $0 != "?" && $0 != "/" && $0 != "#" }).lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name.lowercased() == name }?.value?.trimmingCharacters(in: .whitespaces)
        }

        switch verb {
        case "on", "start":
            if let text = value("for") ?? value("duration") {
                guard let length = Length(text) else { return nil }
                self = .on(length)
            } else if let minutes = value("minutes") {
                guard let length = Length(minutes) else { return nil }
                self = .on(length)
            } else if let time = value("until") ?? value("time") {
                guard let clock = ClockTime(time) else { return nil }
                self = .until(hour: clock.hour, minute: clock.minute)
            } else {
                self = .on(nil)
            }
        case "forever":
            self = .on(.forever)
        case "until":
            guard let clock = (value("time") ?? value("until")).flatMap(ClockTime.init) else { return nil }
            self = .until(hour: clock.hour, minute: clock.minute)
        case "off", "stop":
            self = .off
        case "toggle":
            self = .toggle
        case "hold":
            guard let pid = value("pid").flatMap(Int32.init), pid > 0 else { return nil }
            self = .hold(pid: pid, label: value("label") ?? "pid \(pid)")
        case "release":
            guard let pid = value("pid").flatMap(Int32.init), pid > 0 else { return nil }
            self = .release(pid: pid)
        case "trigger":
            guard let change = TriggerChange(queryItems: items) else { return nil }
            self = .trigger(change)
        default:
            return nil
        }
    }

    var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .on(nil):
            parts.host = "on"
        case .on(let length?):
            parts.host = "on"
            parts.queryItems = [URLQueryItem(name: "for", value: length.text)]
        case .until(let hour, let minute):
            parts.host = "until"
            parts.queryItems = [URLQueryItem(name: "time", value: String(format: "%02d:%02d", hour, minute))]
        case .off:
            parts.host = "off"
        case .toggle:
            parts.host = "toggle"
        case .hold(let pid, let label):
            parts.host = "hold"
            parts.queryItems = [URLQueryItem(name: "pid", value: String(pid)), URLQueryItem(name: "label", value: label)]
        case .release(let pid):
            parts.host = "release"
            parts.queryItems = [URLQueryItem(name: "pid", value: String(pid))]
        case .trigger(let change):
            parts.host = "trigger"
            parts.queryItems = change.queryItems
        }
        return parts.url!
    }
}

/// How long to stay awake: a number of seconds, or until it's turned off
enum Length: Equatable, Hashable, Sendable, Codable {
    case forever
    case seconds(Int)

    static func minutes(_ minutes: Int) -> Length { .seconds(minutes * 60) }
    static func hours(_ hours: Int) -> Length { .seconds(hours * 3600) }

    /// "90" (minutes), "90m", "2h", "1h30m", "1.5h", "45s", "forever"
    init?(_ text: String) {
        let text = text.lowercased().replacingOccurrences(of: " ", with: "")
        if ["forever", "always", "inf", "infinite", "indefinitely", "∞"].contains(text) {
            self = .forever
            return
        }
        if let minutes = Double(text) {
            guard minutes > 0, minutes * 60 < Double(Int32.max) else { return nil }
            self = .seconds(Int((minutes * 60).rounded()))
            return
        }
        // Units in any order of size: 1d2h30m15s, each at most once
        let units: [(Character, Double)] = [("d", 86_400), ("h", 3600), ("m", 60), ("s", 1)]
        var total = 0.0
        var number = ""
        var used = Set<Character>()
        for character in text {
            if character.isNumber || character == "." {
                number.append(character)
            } else if let unit = units.first(where: { $0.0 == character }), !used.contains(character),
                      let value = Double(number) {
                total += value * unit.1
                used.insert(character)
                number = ""
            } else {
                return nil
            }
        }
        // "1h30" means 1h30m
        if !number.isEmpty {
            guard used == ["h"], let minutes = Double(number) else { return nil }
            total += minutes * 60
        }
        guard total >= 1, total < Double(Int32.max) else { return nil }
        self = .seconds(Int(total.rounded()))
    }

    var seconds: Int? {
        if case .seconds(let seconds) = self { return seconds }
        return nil
    }

    /// The short form that parses back: "forever", "90m", "2h", "1h30m", "45s"
    var text: String {
        guard let seconds else { return "forever" }
        if seconds % 60 != 0 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(minutes % 60)m"
    }

    /// For people: "Forever", "15 min", "1 hour", "1 h 30 min"
    var label: String {
        guard let seconds else { return "Forever" }
        if seconds < 60 { return "\(seconds) sec" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if minutes % 60 == 0 { return hours == 1 ? "1 hour" : "\(hours) hours" }
        return "\(hours) h \(minutes % 60) min"
    }
}

/// A time of day: "18:30", "1830", "6pm", "6:30 pm", "noon", "midnight"
struct ClockTime: Equatable, Sendable {
    let hour: Int
    let minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init?(_ text: String) {
        var text = text.lowercased().replacingOccurrences(of: " ", with: "")
        if text == "noon" { self.init(hour: 12, minute: 0); return }
        if text == "midnight" { self.init(hour: 0, minute: 0); return }
        var meridiem: String?
        for suffix in ["am", "pm", "a", "p"] where text.hasSuffix(suffix) {
            meridiem = String(suffix.prefix(1))
            text.removeLast(suffix.count)
            break
        }
        var hour: Int
        var minute = 0
        let pieces = text.split(separator: text.contains(":") ? ":" : ".", omittingEmptySubsequences: false)
        if pieces.count == 2 {
            guard let h = Int(pieces[0]), let m = Int(pieces[1]), pieces[1].count == 2 else { return nil }
            hour = h
            minute = m
        } else if pieces.count == 1, let number = Int(text), text.allSatisfy(\.isNumber) {
            if text.count <= 2 {
                hour = number
            } else if text.count <= 4 {
                hour = number / 100
                minute = number % 100
            } else {
                return nil
            }
        } else {
            return nil
        }
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            if meridiem == "a" { hour = hour == 12 ? 0 : hour } else { hour = hour == 12 ? 12 : hour + 12 }
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.init(hour: hour, minute: minute)
    }

    /// The next time the clock shows this, after `now` (today or tomorrow)
    func next(after now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }
}

/// What the app tells the command line tool about itself, in a small file
/// both can read: Application Support/Taurine/status.json
struct StatusFile: Codable, Equatable, Sendable {
    var awake: Bool
    /// When the timer ends; nil when it's off, forever or only automatic
    var until: Date?
    /// True when a timer with no end is running
    var forever: Bool
    /// Why it's awake, for people: "Timer", "xcodebuild is running"
    var reasons: [String]
    /// Battery too low, so nothing keeps it awake
    var pausedForBattery: Bool
    var updated: Date
    /// New for every write, so the tool can tell when the app has answered
    var writeID: String? = nil
    /// The triggers, for `taurine triggers`
    var triggers: TriggerSettings? = nil
    /// What each trigger is doing now, by its command-line name: "claude is working"
    var triggersNow: [String: String]? = nil

    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Taurine/status.json")
    }

    static func read() -> StatusFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(StatusFile.self, from: data)
    }

    func write() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: Self.url, options: .atomic)
    }
}
