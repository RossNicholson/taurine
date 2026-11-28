import Foundation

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
