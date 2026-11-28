import AppIntents
import Foundation

// Shortcuts actions. They run inside Taurine (macOS starts it in the
// background if it isn't running) and act like the panel's buttons.

struct KeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep Mac Awake"
    static let description = IntentDescription("Keeps your Mac awake for a while, or until you stop it.")

    @Parameter(title: "Minutes", description: "Leave empty to use the length from Taurine's settings. 0 means until you stop it.",
               inclusiveRange: (0, 10_080))
    var minutes: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Keep Mac awake for \(\.$minutes) minutes")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let length: Length? = minutes.map { $0 == 0 ? .forever : .minutes($0) }
        AwakeController.shared.start(length)
        return .result()
    }
}

struct KeepAwakeUntilIntent: AppIntent {
    static let title: LocalizedStringResource = "Keep Mac Awake Until"
    static let description = IntentDescription("Keeps your Mac awake until a time of day.")

    @Parameter(title: "Time")
    var time: Date

    static var parameterSummary: some ParameterSummary {
        Summary("Keep Mac awake until \(\.$time)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Only the time of day counts: the next time the clock shows it
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let end = ClockTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0).next(after: Date())
        AwakeController.shared.start(until: end)
        return .result()
    }
}

struct StopKeepingAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Keeping Mac Awake"
    static let description = IntentDescription("Stops Taurine's timer. Automatic triggers carry on.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AwakeController.shared.stop()
        return .result()
    }
}

struct ToggleAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Keeping Mac Awake"
    static let description = IntentDescription("Turns Taurine on if it's off, and off if it's on.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AwakeController.shared.toggle()
        return .result()
    }
}

struct IsAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Mac Kept Awake?"
    static let description = IntentDescription("Whether Taurine is keeping your Mac awake right now, for any reason.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: AwakeController.shared.isAwake)
    }
}

struct TaurineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: KeepAwakeIntent(), phrases: ["Keep my Mac awake with \(.applicationName)",
                                                         "Crack open a \(.applicationName)"],
                    shortTitle: "Keep Awake", systemImageName: "bolt.fill")
        AppShortcut(intent: StopKeepingAwakeIntent(), phrases: ["Stop \(.applicationName)"],
                    shortTitle: "Stop", systemImageName: "moon.zzz.fill")
        AppShortcut(intent: ToggleAwakeIntent(), phrases: ["Toggle \(.applicationName)"],
                    shortTitle: "Toggle", systemImageName: "power")
    }
}
