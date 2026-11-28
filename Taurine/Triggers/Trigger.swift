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
        added = ((try? c.decodeIfPresent([String].self, forKey: .added)) ?? nil)?.compactMap(TriggerKind.init) ?? []
        paused = Set(((try? c.decodeIfPresent([String].self, forKey: .paused)) ?? nil)?.compactMap(TriggerKind.init) ?? [])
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

/// What a watched command is doing
struct CommandState: Equatable, Sendable {
    var running: Bool
    /// It, or something it started, used the processor since the last look.
    /// Nil on the first look, when there's nothing to compare with.
    var busy: Bool?
}

/// Everything the triggers look at, read from the Mac every few seconds
struct SystemSnapshot: Sendable {
    var now: Date
    /// Watched command name (as typed) → its state
    var commands: [String: CommandState] = [:]
    var runningApps: Set<String> = []
    var frontApp: String?
    var networkBytesPerSecond: Double?
    /// 0...1 across all cores
    var cpuLoad: Double?
    var power = PowerSource.none
    var wifi: String?
    var externalDisplay = false
}

/// Why the Mac is being kept awake right now
struct Reason: Equatable, Identifiable, Sendable {
    enum Source: Equatable, Hashable, Sendable {
        case timer, command(pid: Int32), trigger(TriggerKind)
    }

    var source: Source
    /// For people: "xcodebuild is running", "On Home Wi-Fi"
    var text: String
    /// True while a burst has paused but its grace period hasn't run out
    var windingDown = false

    var id: String { "\(source)" }
}

/// Decides which triggers are active. Remembers when each bursty condition
/// was last true, so a pause shorter than the grace period doesn't end it.
struct TriggerEvaluator {
    private(set) var lastTrue: [String: Date] = [:]

    mutating func evaluate(_ settings: TriggerSettings, _ snapshot: SystemSnapshot,
                           calendar: Calendar = .current) -> [Reason] {
        let now = snapshot.now
        let grace = TimeInterval(settings.graceMinutes * 60)
        var reasons: [Reason] = []

        /// Records a bursty condition; it stays active for the grace period after it was last true
        func bursty(_ key: String, isTrue: Bool, text: String, kind: TriggerKind) {
            if isTrue {
                lastTrue[key] = now
                reasons.append(Reason(source: .trigger(kind), text: text))
            } else if let last = lastTrue[key], now.timeIntervalSince(last) < grace {
                reasons.append(Reason(source: .trigger(kind), text: text, windingDown: true))
            } else {
                lastTrue[key] = nil
            }
        }

        for kind in settings.added where settings.isOn(kind) {
            switch kind {
            case .command:
                var texts: [String] = []
                var winding = false
                for name in settings.commands {
                    let key = "command:\(name.lowercased())"
                    let state = snapshot.commands[name] ?? CommandState(running: false, busy: false)
                    // Not knowing yet (first look) counts as busy, so it doesn't blink off
                    let active = state.running && (!settings.commandsOnlyWhenBusy || state.busy != false)
                    if active {
                        lastTrue[key] = now
                        texts.append(name)
                    } else if let last = lastTrue[key], now.timeIntervalSince(last) < grace {
                        texts.append(name)
                        winding = true
                    } else {
                        lastTrue[key] = nil
                    }
                }
                if !texts.isEmpty {
                    let verb = settings.commandsOnlyWhenBusy ? "working" : "running"
                    let text = texts.count == 1 ? "\(texts[0]) is \(verb)"
                        : "\(Self.list(texts)) are \(verb)"
                    // Winding down only if every one of them is
                    let allWinding = winding && texts.allSatisfy { name in
                        let state = snapshot.commands[name] ?? CommandState(running: false, busy: false)
                        return !(state.running && (!settings.commandsOnlyWhenBusy || state.busy != false))
                    }
                    reasons.append(Reason(source: .trigger(.command), text: text, windingDown: allWinding))
                }

            case .appOpen:
                let open = settings.openApps.filter { snapshot.runningApps.contains($0.bundleID) }
                if !open.isEmpty {
                    let names = open.map(\.name)
                    reasons.append(Reason(source: .trigger(.appOpen),
                                          text: names.count == 1 ? "\(names[0]) is open" : "\(Self.list(names)) are open"))
                }

            case .appFront:
                if let front = snapshot.frontApp, let app = settings.frontApps.first(where: { $0.bundleID == front }) {
                    reasons.append(Reason(source: .trigger(.appFront), text: "Using \(app.name)"))
                }

            case .network:
                let rate = snapshot.networkBytesPerSecond ?? 0
                bursty("network", isTrue: rate >= Double(settings.networkKBps) * 1000,
                       text: "Network busy", kind: .network)

            case .cpu:
                let load = snapshot.cpuLoad ?? 0
                bursty("cpu", isTrue: load * 100 >= Double(settings.cpuPercent),
                       text: "Mac busy", kind: .cpu)

            case .power:
                if snapshot.power.onAC {
                    reasons.append(Reason(source: .trigger(.power), text: "Plugged in"))
                }

            case .wifi:
                if let wifi = snapshot.wifi, settings.wifiNetworks.contains(wifi) {
                    reasons.append(Reason(source: .trigger(.wifi), text: "On \(wifi)"))
                }

            case .display:
                if snapshot.externalDisplay {
                    reasons.append(Reason(source: .trigger(.display), text: "External display connected"))
                }

            case .schedule:
                if Self.inSchedule(settings, at: now, calendar: calendar) {
                    let end = settings.scheduleEnd
                    let text = settings.scheduleStart == end ? "Set hours, all day"
                        : "Set hours, until \(String(format: "%02d:%02d", end / 60, end % 60))"
                    reasons.append(Reason(source: .trigger(.schedule), text: text))
                }
            }
        }
        return reasons
    }

    /// Inside the set hours? A span that ends before it starts runs overnight,
    /// and belongs to the day it started on. Equal start and end mean all day.
    static func inSchedule(_ settings: TriggerSettings, at date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday else { return false }
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let start = settings.scheduleStart
        let end = settings.scheduleEnd
        let days = settings.scheduleDays
        if start == end { return days.contains(weekday) }
        if start < end { return days.contains(weekday) && minute >= start && minute < end }
        let yesterday = weekday == 1 ? 7 : weekday - 1
        return (days.contains(weekday) && minute >= start) || (days.contains(yesterday) && minute < end)
    }

    /// "a", "a and b", "a, b and c"
    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default: return items.dropLast().joined(separator: ", ") + " and " + items.last!
        }
    }
}
