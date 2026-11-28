import Foundation

/// The kinds of thing that can keep the Mac awake by themselves
enum TriggerKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case command, appOpen, appFront, network, cpu, power, wifi, display, schedule

    var id: String { rawValue }

    var title: String {
        switch self {
        case .command: "While a command runs"
        case .appOpen: "While an app is open"
        case .appFront: "While an app is in front"
        case .network: "While downloading"
        case .cpu: "While the Mac is busy"
        case .power: "While plugged in"
        case .wifi: "On a Wi-Fi network"
        case .display: "With an external display"
        case .schedule: "During set hours"
        }
    }

    /// One line for the "Add a trigger" menu
    var blurb: String {
        switch self {
        case .command: "Claude Code, builds, brew, scripts…"
        case .appOpen: "Any time a chosen app is running"
        case .appFront: "Only while you're using a chosen app"
        case .network: "Downloads, uploads, backups, syncing"
        case .cpu: "Renders, exports, compiling"
        case .power: "Whenever it's on the charger"
        case .wifi: "At home, at the office…"
        case .display: "When a monitor is plugged in"
        case .schedule: "e.g. weekdays 9 to 5"
        }
    }

    var symbol: String {
        switch self {
        case .command: "terminal"
        case .appOpen: "macwindow"
        case .appFront: "macwindow.on.rectangle"
        case .network: "arrow.up.arrow.down"
        case .cpu: "cpu"
        case .power: "powerplug"
        case .wifi: "wifi"
        case .display: "display"
        case .schedule: "calendar"
        }
    }

    /// Conditions that come and go in bursts wait a little before letting go
    var hasGrace: Bool { self == .command || self == .network || self == .cpu }
}

struct WatchedApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

/// Which triggers are set up, and how
struct TriggerSettings: Codable, Equatable, Sendable {
    /// In the order they were added; shown in the panel
    var added: [TriggerKind] = []
    /// Added but switched off for now
    var paused: Set<TriggerKind> = []

    /// Command names, e.g. "claude", "xcodebuild", "brew"
    var commands: [String] = []
    /// Only while the command (or anything it started) is using the processor,
    /// so an idle Claude Code session at its prompt doesn't count
    var commandsOnlyWhenBusy = true
    var openApps: [WatchedApp] = []
    var frontApps: [WatchedApp] = []
    /// Kilobytes a second, in and out together
    var networkKBps = 100
    /// Percent of the whole processor
    var cpuPercent = 50
    var wifiNetworks: [String] = []
    /// Calendar weekdays: 1 is Sunday
    var scheduleDays: Set<Int> = [2, 3, 4, 5, 6]
    /// Minutes after midnight
    var scheduleStart = 9 * 60
    var scheduleEnd = 17 * 60
    /// How long a command, download or busy spell can pause before it counts as over
    var graceMinutes = 2

    static let networkOptions = [20, 100, 1000]
    static let cpuOptions = [25, 50, 75]
    static let graceOptions = [1, 2, 5, 10]
    /// Offered as one-click additions to the command trigger
    static let commandSuggestions = ["claude", "xcodebuild", "swift", "brew", "make", "npm", "cargo", "ffmpeg", "rsync", "Unity"]

    init() {}

    func isOn(_ kind: TriggerKind) -> Bool { added.contains(kind) && !paused.contains(kind) }

    var hasAnyOn: Bool { added.contains { !paused.contains($0) } }

    mutating func add(_ kind: TriggerKind) {
        if !added.contains(kind) { added.append(kind) }
        paused.remove(kind)
    }

    mutating func remove(_ kind: TriggerKind) {
        added.removeAll { $0 == kind }
        paused.remove(kind)
    }

    mutating func setOn(_ kind: TriggerKind, _ on: Bool) {
        if on { paused.remove(kind) } else { paused.insert(kind) }
    }

    /// Settings saved by an older version may lack newer fields: keep the defaults for those
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = TriggerSettings()
        // Unknown kinds (from a newer version) are dropped, not fatal
        added = ((try? c.decodeIfPresent([String].self, forKey: .added)) ?? nil)?.compactMap { TriggerKind(rawValue: $0) } ?? []
        paused = Set(((try? c.decodeIfPresent([String].self, forKey: .paused)) ?? nil)?.compactMap { TriggerKind(rawValue: $0) } ?? [])
        commands = (try? c.decodeIfPresent([String].self, forKey: .commands)) ?? nil ?? fallback.commands
        commandsOnlyWhenBusy = (try? c.decodeIfPresent(Bool.self, forKey: .commandsOnlyWhenBusy)) ?? nil ?? fallback.commandsOnlyWhenBusy
        openApps = (try? c.decodeIfPresent([WatchedApp].self, forKey: .openApps)) ?? nil ?? []
        frontApps = (try? c.decodeIfPresent([WatchedApp].self, forKey: .frontApps)) ?? nil ?? []
        networkKBps = (try? c.decodeIfPresent(Int.self, forKey: .networkKBps)) ?? nil ?? fallback.networkKBps
        cpuPercent = (try? c.decodeIfPresent(Int.self, forKey: .cpuPercent)) ?? nil ?? fallback.cpuPercent
        wifiNetworks = (try? c.decodeIfPresent([String].self, forKey: .wifiNetworks)) ?? nil ?? []
        scheduleDays = (try? c.decodeIfPresent(Set<Int>.self, forKey: .scheduleDays)) ?? nil ?? fallback.scheduleDays
        scheduleStart = (try? c.decodeIfPresent(Int.self, forKey: .scheduleStart)) ?? nil ?? fallback.scheduleStart
        scheduleEnd = (try? c.decodeIfPresent(Int.self, forKey: .scheduleEnd)) ?? nil ?? fallback.scheduleEnd
        graceMinutes = (try? c.decodeIfPresent(Int.self, forKey: .graceMinutes)) ?? nil ?? fallback.graceMinutes
        // Hand-edited or damaged settings: keep numbers in range (bad days would crash the panel)
        scheduleDays = scheduleDays.filter { (1...7).contains($0) }
        if !(0..<1440).contains(scheduleStart) { scheduleStart = fallback.scheduleStart }
        if !(0..<1440).contains(scheduleEnd) { scheduleEnd = fallback.scheduleEnd }
        if !(1...1_000_000).contains(networkKBps) { networkKBps = fallback.networkKBps }
        if !(1...100).contains(cpuPercent) { cpuPercent = fallback.cpuPercent }
        if !(0...120).contains(graceMinutes) { graceMinutes = fallback.graceMinutes }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(added.map(\.rawValue), forKey: .added)
        try c.encode(paused.map(\.rawValue).sorted(), forKey: .paused)
        try c.encode(commands, forKey: .commands)
        try c.encode(commandsOnlyWhenBusy, forKey: .commandsOnlyWhenBusy)
        try c.encode(openApps, forKey: .openApps)
        try c.encode(frontApps, forKey: .frontApps)
        try c.encode(networkKBps, forKey: .networkKBps)
        try c.encode(cpuPercent, forKey: .cpuPercent)
        try c.encode(wifiNetworks, forKey: .wifiNetworks)
        try c.encode(scheduleDays.sorted(), forKey: .scheduleDays)
        try c.encode(scheduleStart, forKey: .scheduleStart)
        try c.encode(scheduleEnd, forKey: .scheduleEnd)
        try c.encode(graceMinutes, forKey: .graceMinutes)
    }

    private enum CodingKeys: String, CodingKey {
        case added, paused, commands, commandsOnlyWhenBusy, openApps, frontApps, networkKBps, cpuPercent,
             wifiNetworks, scheduleDays, scheduleStart, scheduleEnd, graceMinutes
    }
}


// MARK: - Words, for the panel and the command line

enum ScheduleText {
    static let initials = ["S", "M", "T", "W", "T", "F", "S"]

    static func time(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "Weekdays 09:00 to 17:00", "Every day, all day"
    static func summary(_ t: TriggerSettings) -> String {
        let days: String
        switch t.scheduleDays {
        case [2, 3, 4, 5, 6]: days = "Weekdays"
        case [1, 7]: days = "Weekends"
        case Set(1...7): days = "Every day"
        case []: return "No days chosen"
        default:
            let names = Calendar(identifier: .gregorian).shortWeekdaySymbols
            days = t.scheduleDays.sorted { (($0 + 5) % 7) < (($1 + 5) % 7) }.map { names[$0 - 1] }.joined(separator: " ")
        }
        if t.scheduleStart == t.scheduleEnd { return "\(days), all day" }
        return "\(days) \(time(t.scheduleStart)) to \(time(t.scheduleEnd))"
    }
}

extension TriggerKind {
    /// The name on the command line: `taurine trigger add app-open Xcode`
    var cliName: String {
        switch self {
        case .command: "command"
        case .appOpen: "app-open"
        case .appFront: "app-front"
        case .network: "network"
        case .cpu: "cpu"
        case .power: "power"
        case .wifi: "wifi"
        case .display: "display"
        case .schedule: "schedule"
        }
    }

    /// Takes the command-line name, or a few obvious other words for it
    init?(cliName: String) {
        switch cliName.lowercased() {
        case "command", "commands", "cmd": self = .command
        case "app-open", "app", "apps", "open", "appopen": self = .appOpen
        case "app-front", "front", "appfront": self = .appFront
        case "network", "net", "download", "downloading": self = .network
        case "cpu", "busy", "processor": self = .cpu
        case "power", "charger", "plugged", "plugged-in": self = .power
        case "wifi", "wi-fi": self = .wifi
        case "display", "monitor", "screen": self = .display
        case "schedule", "hours", "time": self = .schedule
        default: return nil
        }
    }

    /// Takes a list of values (commands, apps, networks)
    var hasList: Bool { self == .command || self == .appOpen || self == .appFront || self == .wifi }
}

extension TriggerSettings {
    /// "1.5 MB/s", "100 KB/s"
    static func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= 1_000_000 { return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000) }
        return "\(Int((bytesPerSecond / 1000).rounded())) KB/s"
    }

    /// A picker's choices, plus a value set from the command line that isn't one of them
    static func options(_ base: [Int], with value: Int) -> [Int] {
        base.contains(value) ? base : (base + [value]).sorted()
    }

    /// What a trigger watches, in words: "claude, make (only while working)"
    func setup(of kind: TriggerKind) -> String {
        switch kind {
        case .command:
            guard !commands.isEmpty else { return "no commands chosen" }
            return commands.joined(separator: ", ") + (commandsOnlyWhenBusy ? " (only while working)" : " (while running)")
        case .appOpen: return openApps.isEmpty ? "no apps chosen" : openApps.map(\.name).joined(separator: ", ")
        case .appFront: return frontApps.isEmpty ? "no apps chosen" : frontApps.map(\.name).joined(separator: ", ")
        case .network: return "over " + Self.rate(Double(networkKBps) * 1000)
        case .cpu: return "over \(cpuPercent)% busy"
        case .power: return "on the charger"
        case .wifi: return wifiNetworks.isEmpty ? "no networks chosen" : wifiNetworks.joined(separator: ", ")
        case .display: return "any screen but the built-in one"
        case .schedule: return ScheduleText.summary(self)
        }
    }

    /// Makes a change asked for from the command line
    mutating func apply(_ change: TriggerChange) {
        switch change {
        case .add(let kind, let values):
            add(kind)
            switch kind {
            case .command: commands = Self.adding(values, to: commands)
            case .wifi: wifiNetworks = Self.adding(values, to: wifiNetworks)
            case .appOpen: openApps = Self.adding(values.compactMap(WatchedApp.init(value:)), to: openApps)
            case .appFront: frontApps = Self.adding(values.compactMap(WatchedApp.init(value:)), to: frontApps)
            default: break
            }
        case .remove(let kind, let values):
            guard !values.isEmpty else { remove(kind); return }
            let gone = Set(values.map { $0.lowercased() })
            switch kind {
            case .command: commands.removeAll { gone.contains($0.lowercased()) }
            case .wifi: wifiNetworks.removeAll { gone.contains($0.lowercased()) }
            case .appOpen: openApps.removeAll { $0.matches(gone) }
            case .appFront: frontApps.removeAll { $0.matches(gone) }
            default: remove(kind)
            }
        case .setOn(let kind, let on):
            setOn(kind, on)
        case .onlyWhileWorking(let on):
            commandsOnlyWhenBusy = on
        case .threshold(let kind, let value):
            if kind == .network { networkKBps = value }
            if kind == .cpu { cpuPercent = value }
        case .schedule(let days, let start, let end):
            scheduleDays = days
            scheduleStart = start
            scheduleEnd = end
        case .wait(let minutes):
            graceMinutes = minutes
        }
    }

    /// Adds apps that aren't there yet (by bundle ID: names can differ), keeping the order
    private static func adding(_ new: [WatchedApp], to list: [WatchedApp]) -> [WatchedApp] {
        var result = list
        for app in new where !result.contains(where: { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }) {
            result.append(app)
        }
        return result
    }

    /// Why a change can't be made, in words for the command line; nil when it can
    func problem(with change: TriggerChange) -> String? {
        func missing(_ kind: TriggerKind) -> String? {
            added.contains(kind) ? nil
                : "there's no \(kind.cliName) trigger. Add it with: taurine trigger add \(kind.cliName)"
        }
        switch change {
        case .add, .wait:
            return nil
        case .setOn(let kind, _), .threshold(let kind, _):
            return missing(kind)
        case .onlyWhileWorking:
            return missing(.command)
        case .schedule:
            return missing(.schedule)
        case .remove(let kind, let values):
            if let missing = missing(kind) { return missing }
            for value in values {
                let wanted = value.lowercased()
                let there: Bool
                switch kind {
                case .command: there = commands.contains { $0.lowercased() == wanted }
                case .wifi: there = wifiNetworks.contains { $0.lowercased() == wanted }
                case .appOpen: there = openApps.contains { $0.matches([wanted]) }
                case .appFront: there = frontApps.contains { $0.matches([wanted]) }
                default: there = true
                }
                if !there { return "\(value) isn't in the \(kind.cliName) trigger" }
            }
            return nil
        }
    }

    private static func adding(_ new: [String], to list: [String]) -> [String] {
        var result = list
        for item in new where !item.isEmpty && !result.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
            result.append(item)
        }
        return result
    }
}

extension WatchedApp {
    /// The app at this location, named as Finder shows it
    init?(bundleURL url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        self.init(bundleID: id, name: name)
    }

    /// Apps travel in links as "bundle.id|Name"
    var value: String { "\(bundleID)|\(name)" }

    init?(value: String) {
        let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
        guard let id = parts.first, !id.isEmpty else { return nil }
        self.init(bundleID: id, name: parts.count > 1 && !parts[1].isEmpty ? parts[1] : id)
    }

    /// Named by its name or bundle ID, any case
    func matches(_ names: Set<String>) -> Bool {
        names.contains(name.lowercased()) || names.contains(bundleID.lowercased())
    }
}

/// A change to the triggers from the command line, sent to the app as a link:
/// taurine://trigger?do=add&kind=command&value=claude
enum TriggerChange: Equatable, Sendable {
    /// Adds the trigger (or switches it back on) with these commands, apps or networks
    case add(TriggerKind, [String])
    /// Takes these values out, or the whole trigger when there are none
    case remove(TriggerKind, [String])
    case setOn(TriggerKind, Bool)
    /// Commands count only while they're working (true), or whenever they run
    case onlyWhileWorking(Bool)
    /// Network in KB/s, CPU in percent
    case threshold(TriggerKind, Int)
    /// Days are 1 (Sunday) to 7; times are minutes after midnight
    case schedule(days: Set<Int>, start: Int, end: Int)
    /// Minutes to wait before letting go
    case wait(Int)

    var queryItems: [URLQueryItem] {
        func item(_ name: String, _ value: String) -> URLQueryItem { URLQueryItem(name: name, value: value) }
        switch self {
        case .add(let kind, let values):
            return [item("do", "add"), item("kind", kind.cliName)] + values.map { item("value", $0) }
        case .remove(let kind, let values):
            return [item("do", "remove"), item("kind", kind.cliName)] + values.map { item("value", $0) }
        case .setOn(let kind, let on):
            return [item("do", on ? "on" : "off"), item("kind", kind.cliName)]
        case .onlyWhileWorking(let on):
            return [item("do", "working"), item("value", on ? "yes" : "no")]
        case .threshold(let kind, let value):
            return [item("do", "threshold"), item("kind", kind.cliName), item("value", String(value))]
        case .schedule(let days, let start, let end):
            return [item("do", "schedule"), item("days", days.sorted().map(String.init).joined(separator: ",")),
                    item("start", String(start)), item("end", String(end))]
        case .wait(let minutes):
            return [item("do", "wait"), item("value", String(minutes))]
        }
    }

    init?(queryItems items: [URLQueryItem]) {
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let values = items.filter { $0.name == "value" }.compactMap(\.value)
        let kind = value("kind").flatMap(TriggerKind.init(cliName:))
        switch value("do") {
        case "add": guard let kind else { return nil }; self = .add(kind, values)
        case "remove": guard let kind else { return nil }; self = .remove(kind, values)
        case "on": guard let kind else { return nil }; self = .setOn(kind, true)
        case "off": guard let kind else { return nil }; self = .setOn(kind, false)
        case "working":
            guard let v = values.first, v == "yes" || v == "no" else { return nil }
            self = .onlyWhileWorking(v == "yes")
        case "threshold":
            guard let kind, kind == .network || kind == .cpu, let n = values.first.flatMap(Int.init),
                  kind == .network ? (1...1_000_000).contains(n) : (1...100).contains(n) else { return nil }
            self = .threshold(kind, n)
        case "schedule":
            let days = Set((value("days") ?? "").split(separator: ",").compactMap { Int($0) })
            guard !days.isEmpty, days.allSatisfy((1...7).contains),
                  let start = value("start").flatMap(Int.init), let end = value("end").flatMap(Int.init),
                  (0..<1440).contains(start), (0..<1440).contains(end) else { return nil }
            self = .schedule(days: days, start: start, end: end)
        case "wait":
            guard let n = values.first.flatMap(Int.init), (0...120).contains(n) else { return nil }
            self = .wait(n)
        default:
            return nil
        }
    }
}
