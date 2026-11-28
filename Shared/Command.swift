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
///     taurine://trigger?key=…&reply=…&change=do%3Dadd%26kind%3Dcommand…   (see TriggerRequest)
enum Command: Equatable, Sendable {
    /// nil length: the default from Settings
    case on(Length?)
    case until(hour: Int, minute: Int)
    case off
    case toggle
    case hold(pid: Int32, label: String)
    case release(pid: Int32)
    case trigger(TriggerRequest)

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
            guard let request = TriggerRequest(queryItems: items) else { return nil }
            self = .trigger(request)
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
        case .trigger(let request):
            parts.host = "trigger"
            parts.queryItems = request.queryItems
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
            // At least a second once rounded: "0.001" isn't a timer
            guard (minutes * 60).rounded() >= 1, minutes * 60 < Double(Int32.max) else { return nil }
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
        guard total.rounded() >= 1, total < Double(Int32.max) else { return nil }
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
    /// The last trigger request the app answered (its `reply`), and why it refused, if it did
    var answered: String? = nil
    var refused: String? = nil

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

/// Trigger changes from the `taurine` tool. They change saved settings, so the
/// app only takes them with the key in `CLIKey`, which web pages and other
/// people can't read. All the changes apply together, or none do.
struct TriggerRequest: Equatable, Sendable {
    var changes: [TriggerChange]
    /// Echoed back in the status file, so the tool knows which answer is its own
    var reply: String
    var key: String

    var queryItems: [URLQueryItem] {
        [URLQueryItem(name: "key", value: key), URLQueryItem(name: "reply", value: reply)]
            + changes.map { change in
                var inner = URLComponents()
                inner.queryItems = change.queryItems
                return URLQueryItem(name: "change", value: inner.percentEncodedQuery)
            }
    }

    init(changes: [TriggerChange], reply: String = UUID().uuidString, key: String) {
        self.changes = changes
        self.reply = reply
        self.key = key
    }

    init?(queryItems items: [URLQueryItem]) {
        guard let key = items.first(where: { $0.name == "key" })?.value, !key.isEmpty,
              let reply = items.first(where: { $0.name == "reply" })?.value, !reply.isEmpty else { return nil }
        var changes: [TriggerChange] = []
        for item in items where item.name == "change" {
            var inner = URLComponents()
            inner.percentEncodedQuery = item.value
            guard let change = TriggerChange(queryItems: inner.queryItems ?? []) else { return nil }
            changes.append(change)
        }
        guard !changes.isEmpty else { return nil }
        self.init(changes: changes, reply: reply, key: key)
    }
}

/// A private key shared by the app and its `taurine` tool, in a file only this
/// user can read. Whichever runs first makes it.
enum CLIKey {
    static var url: URL { StatusFile.url.deletingLastPathComponent().appendingPathComponent("cli-key") }

    static func read() -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let key = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return key.count >= 32 ? key : nil
    }

    static func readOrMake() -> String {
        if let key = read() { return key }
        let key = (0..<2).map { _ in UUID().uuidString }.joined().replacingOccurrences(of: "-", with: "")
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Made only readable by this user; if the other side won the race, use theirs
        let temporary = url.path + ".\(getpid()).new"
        defer { unlink(temporary) }
        if FileManager.default.createFile(atPath: temporary, contents: Data(key.utf8),
                                          attributes: [.posixPermissions: 0o600]),
           link(temporary, url.path) == 0 {
            return key
        }
        return read() ?? key
    }
}
