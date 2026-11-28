#if DEBUG
import Foundation

/// Sample state for checking the design and for screenshots: a timer with
/// some time gone, a held build and a couple of triggers. Debug builds only.
@MainActor
enum Demo {
    static func show(on controller: AwakeController, prefs: Preferences, now: Date = Date()) {
        var triggers = TriggerSettings()
        triggers.add(.command)
        triggers.add(.appOpen)
        triggers.add(.network)
        triggers.add(.schedule)
        triggers.setOn(.schedule, false)
        triggers.commands = ["claude", "xcodebuild"]
        triggers.openApps = [WatchedApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")]
        prefs.triggers = triggers
        prefs.awakeSeconds = sampleStats(now: now)
        controller.showDemo(
            timer: AwakeTimer(started: now.addingTimeInterval(-38 * 60), ends: now.addingTimeInterval(82 * 60 + 14)),
            holds: [Hold(pid: 99_999, label: "make release", since: now.addingTimeInterval(-6 * 60))],
            triggers: [Reason(source: .trigger(.command), text: "claude is working")])
    }

    static func sampleStats(now: Date) -> [String: Double] {
        let hours: [Double] = [2.5, 6.2, 4.1, 0.6, 7.4, 3.3, 1.7]
        var seconds: [String: Double] = [:]
        for (back, value) in hours.reversed().enumerated() {
            if let day = Calendar.current.date(byAdding: .day, value: -back, to: now) {
                seconds[Stats.day(of: day)] = value * 3600
            }
        }
        return seconds
    }
}

extension AwakeController {
    /// Shows sample state without holding any power assertions
    func showDemo(timer: AwakeTimer?, holds: [Hold] = [], triggers: [Reason] = [], power: PowerSource? = nil,
                  pausedForBattery: Bool = false) {
        setDemoState(timer: timer, holds: holds, triggers: triggers, power: power ?? self.power,
                     pausedForBattery: pausedForBattery)
    }
}
#endif
