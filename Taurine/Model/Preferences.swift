import Foundation

/// Taurine's settings, kept in UserDefaults. Tests pass their own defaults.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    /// The lengths offered in the panel and in Settings
    nonisolated static let lengths: [Length] = [.forever, .minutes(15), .minutes(30), .hours(1), .hours(2), .hours(4), .hours(8)]

    let defaults: UserDefaults

    /// What the Keep awake button, right-click, the shortcut and `taurine on` use
    @Published var defaultLength: Length { didSet { save(defaultLength, Keys.defaultLength) } }
    /// Timers keep the screen on too (otherwise only the Mac stays awake)
    @Published var keepScreenOn: Bool { didSet { defaults.set(keepScreenOn, forKey: Keys.keepScreenOn) } }
    /// Triggers and `taurine while` keep the screen on too
    @Published var automaticKeepsScreenOn: Bool { didSet { defaults.set(automaticKeepsScreenOn, forKey: Keys.automaticKeepsScreenOn) } }
    @Published var showTimeInMenuBar: Bool { didSet { defaults.set(showTimeInMenuBar, forKey: Keys.showTimeInMenuBar) } }
    @Published var notifyWhenDone: Bool { didSet { defaults.set(notifyWhenDone, forKey: Keys.notifyWhenDone) } }
    @Published var startOnLaunch: Bool { didSet { defaults.set(startOnLaunch, forKey: Keys.startOnLaunch) } }

    @Published var lowBatteryStop: Bool { didSet { defaults.set(lowBatteryStop, forKey: Keys.lowBatteryStop) } }
    /// Percent
    @Published var lowBatteryLevel: Int { didSet { defaults.set(lowBatteryLevel, forKey: Keys.lowBatteryLevel) } }
    @Published var stopWhenUnplugged: Bool { didSet { defaults.set(stopWhenUnplugged, forKey: Keys.stopWhenUnplugged) } }

    @Published var closedLid: Bool { didSet { defaults.set(closedLid, forKey: Keys.closedLid) } }
    @Published var closedLidOnlyOnPower: Bool { didSet { defaults.set(closedLidOnlyOnPower, forKey: Keys.closedLidOnlyOnPower) } }

    @Published var lookActive: Bool { didSet { defaults.set(lookActive, forKey: Keys.lookActive) } }
    @Published var hotKey: HotKeyCombo? { didSet { save(hotKey, Keys.hotKey) } }
    @Published var showStats: Bool { didSet { defaults.set(showStats, forKey: Keys.showStats) } }

    @Published var triggers: TriggerSettings { didSet { save(triggers, Keys.triggers) } }
    /// Day ("yyyy-MM-dd") → seconds awake
    @Published var awakeSeconds: [String: Double] { didSet { defaults.set(awakeSeconds, forKey: Keys.awakeSeconds) } }

    enum Keys {
        static let defaultLength = "defaultLength"
        static let keepScreenOn = "keepScreenOn"
        static let automaticKeepsScreenOn = "automaticKeepsScreenOn"
        static let showTimeInMenuBar = "showTimeInMenuBar"
        static let notifyWhenDone = "notifyWhenDone"
        static let startOnLaunch = "startOnLaunch"
        static let lowBatteryStop = "lowBatteryStop"
        static let lowBatteryLevel = "lowBatteryLevel"
        static let stopWhenUnplugged = "stopWhenUnplugged"
        static let closedLid = "closedLid"
        static let closedLidOnlyOnPower = "closedLidOnlyOnPower"
        static let lookActive = "lookActive"
        static let hotKey = "hotKey"
        static let showStats = "showStats"
        static let triggers = "triggers"
        static let awakeSeconds = "awakeSeconds"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaultLength = Self.load(Length.self, Keys.defaultLength, defaults) ?? .forever
        keepScreenOn = defaults.object(forKey: Keys.keepScreenOn) as? Bool ?? true
        automaticKeepsScreenOn = defaults.bool(forKey: Keys.automaticKeepsScreenOn)
        showTimeInMenuBar = defaults.bool(forKey: Keys.showTimeInMenuBar)
        notifyWhenDone = defaults.object(forKey: Keys.notifyWhenDone) as? Bool ?? true
        startOnLaunch = defaults.bool(forKey: Keys.startOnLaunch)
        lowBatteryStop = defaults.object(forKey: Keys.lowBatteryStop) as? Bool ?? true
        lowBatteryLevel = defaults.object(forKey: Keys.lowBatteryLevel) as? Int ?? 20
        stopWhenUnplugged = defaults.bool(forKey: Keys.stopWhenUnplugged)
        closedLid = defaults.bool(forKey: Keys.closedLid)
        closedLidOnlyOnPower = defaults.object(forKey: Keys.closedLidOnlyOnPower) as? Bool ?? true
        lookActive = defaults.bool(forKey: Keys.lookActive)
        hotKey = Self.load(HotKeyCombo.self, Keys.hotKey, defaults)
        showStats = defaults.object(forKey: Keys.showStats) as? Bool ?? true
        triggers = Self.load(TriggerSettings.self, Keys.triggers, defaults) ?? TriggerSettings()
        awakeSeconds = (defaults.dictionary(forKey: Keys.awakeSeconds) as? [String: Double]) ?? [:]
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
