import XCTest
@testable import Taurine

final class TriggerTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(weekday: Int, hour: Int, minute: Int = 0) -> Date {
        // 2026-11-22 is a Sunday (weekday 1)
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 21 + weekday, hour: hour, minute: minute))!
    }

    func testOnlyAddedAndOnTriggersCount() {
        var settings = TriggerSettings()
        let snapshot = SystemSnapshot(now: Date(), power: .none, externalDisplay: true)
        var evaluator = TriggerEvaluator()
        XCTAssertTrue(evaluator.evaluate(settings, snapshot).isEmpty)
        settings.add(.power)
        settings.add(.display)
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).map(\.text), ["Plugged in", "External display connected"])
        settings.setOn(.power, false)
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).map(\.text), ["External display connected"])
        settings.remove(.display)
        XCTAssertTrue(evaluator.evaluate(settings, snapshot).isEmpty)
    }

    func testCommandsWaitForTheGracePeriod() {
        var settings = TriggerSettings()
        settings.add(.command)
        settings.commands = ["claude"]
        settings.graceMinutes = 2
        var evaluator = TriggerEvaluator()
        let start = Date()
        var snapshot = SystemSnapshot(now: start, power: .none)

        snapshot.commands = ["claude": CommandState(running: true, busy: true)]
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).first?.text, "claude is working")

        // Idle at its prompt: still counts for two minutes, winding down
        snapshot.now = start.addingTimeInterval(60)
        snapshot.commands = ["claude": CommandState(running: true, busy: false)]
        let winding = evaluator.evaluate(settings, snapshot)
        XCTAssertEqual(winding.count, 1)
        XCTAssertTrue(winding[0].windingDown)

        snapshot.now = start.addingTimeInterval(125)
        XCTAssertTrue(evaluator.evaluate(settings, snapshot).isEmpty)

        // Without "only while working", running is enough
        settings.commandsOnlyWhenBusy = false
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).first?.text, "claude is running")
    }

    func testFirstLookAtACommandCountsAsBusy() {
        var settings = TriggerSettings()
        settings.add(.command)
        settings.commands = ["make"]
        var evaluator = TriggerEvaluator()
        var snapshot = SystemSnapshot(now: Date(), power: .none)
        snapshot.commands = ["make": CommandState(running: true, busy: nil)]
        XCTAssertFalse(evaluator.evaluate(settings, snapshot).isEmpty)
    }

    func testSeveralCommandsAreListed() {
        var settings = TriggerSettings()
        settings.add(.command)
        settings.commands = ["claude", "xcodebuild", "brew"]
        settings.commandsOnlyWhenBusy = false
        var evaluator = TriggerEvaluator()
        var snapshot = SystemSnapshot(now: Date(), power: .none)
        snapshot.commands = ["claude": CommandState(running: true, busy: false),
                             "xcodebuild": CommandState(running: true, busy: true),
                             "brew": CommandState(running: false, busy: false)]
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).first?.text, "claude and xcodebuild are running")
    }

    func testNetworkAndCPUThresholds() {
        var settings = TriggerSettings()
        settings.add(.network)
        settings.add(.cpu)
        settings.networkKBps = 100
        settings.cpuPercent = 50
        settings.graceMinutes = 1
        var evaluator = TriggerEvaluator()
        let start = Date()
        var snapshot = SystemSnapshot(now: start, power: .none)
        snapshot.networkBytesPerSecond = 99_000
        snapshot.cpuLoad = 0.49
        XCTAssertTrue(evaluator.evaluate(settings, snapshot).isEmpty)
        snapshot.networkBytesPerSecond = 2_000_000
        snapshot.cpuLoad = 0.8
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).count, 2)
        snapshot.now = start.addingTimeInterval(30)
        snapshot.networkBytesPerSecond = 0
        snapshot.cpuLoad = 0.05
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).filter(\.windingDown).count, 2)
        snapshot.now = start.addingTimeInterval(61)
        XCTAssertTrue(evaluator.evaluate(settings, snapshot).isEmpty)
    }

    func testAppsWiFiAndPower() {
        var settings = TriggerSettings()
        settings.add(.appOpen)
        settings.add(.appFront)
        settings.add(.wifi)
        settings.add(.power)
        settings.openApps = [WatchedApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")]
        settings.frontApps = [WatchedApp(bundleID: "com.apple.Keynote", name: "Keynote")]
        settings.wifiNetworks = ["Home"]
        var evaluator = TriggerEvaluator()
        var snapshot = SystemSnapshot(now: Date(), power: PowerSource(hasBattery: true, percent: 80, onAC: false, charging: false))
        snapshot.runningApps = ["com.apple.dt.Xcode", "com.apple.Keynote"]
        snapshot.frontApp = "com.apple.finder"
        snapshot.wifi = "Office"
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).map(\.text), ["Xcode is open"])
        snapshot.frontApp = "com.apple.Keynote"
        snapshot.wifi = "Home"
        snapshot.power.onAC = true
        XCTAssertEqual(evaluator.evaluate(settings, snapshot).map(\.text),
                       ["Xcode is open", "Using Keynote", "On Home", "Plugged in"])
    }

    func testSchedule() {
        var settings = TriggerSettings()
        settings.scheduleDays = [2, 3, 4, 5, 6]
        settings.scheduleStart = 9 * 60
        settings.scheduleEnd = 17 * 60
        XCTAssertTrue(TriggerEvaluator.inSchedule(settings, at: date(weekday: 2, hour: 9), calendar: calendar))
        XCTAssertTrue(TriggerEvaluator.inSchedule(settings, at: date(weekday: 6, hour: 16, minute: 59), calendar: calendar))
        XCTAssertFalse(TriggerEvaluator.inSchedule(settings, at: date(weekday: 6, hour: 17), calendar: calendar))
        XCTAssertFalse(TriggerEvaluator.inSchedule(settings, at: date(weekday: 7, hour: 12), calendar: calendar))

        // Overnight: Friday 22:00 to 06:00 runs into Saturday morning
        settings.scheduleDays = [6]
        settings.scheduleStart = 22 * 60
        settings.scheduleEnd = 6 * 60
        XCTAssertTrue(TriggerEvaluator.inSchedule(settings, at: date(weekday: 6, hour: 23), calendar: calendar))
        XCTAssertTrue(TriggerEvaluator.inSchedule(settings, at: date(weekday: 7, hour: 5), calendar: calendar))
        XCTAssertFalse(TriggerEvaluator.inSchedule(settings, at: date(weekday: 6, hour: 5), calendar: calendar))

        // Same start and end: all day
        settings.scheduleStart = 0
        settings.scheduleEnd = 0
        XCTAssertTrue(TriggerEvaluator.inSchedule(settings, at: date(weekday: 6, hour: 3), calendar: calendar))
        XCTAssertFalse(TriggerEvaluator.inSchedule(settings, at: date(weekday: 5, hour: 3), calendar: calendar))
    }

    func testSettingsSurviveSavingAndOldVersions() throws {
        var settings = TriggerSettings()
        settings.add(.command)
        settings.add(.wifi)
        settings.setOn(.wifi, false)
        settings.commands = ["claude"]
        settings.scheduleDays = [1, 7]
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(TriggerSettings.self, from: data), settings)

        // Missing fields take their defaults; unknown kinds are dropped
        let old = Data(#"{"added": ["command", "teleport"], "commands": ["make"]}"#.utf8)
        let decoded = try JSONDecoder().decode(TriggerSettings.self, from: old)
        XCTAssertEqual(decoded.added, [.command])
        XCTAssertEqual(decoded.commands, ["make"])
        XCTAssertEqual(decoded.graceMinutes, TriggerSettings().graceMinutes)
        XCTAssertTrue(decoded.commandsOnlyWhenBusy)
    }

    func testDamagedSettingsAreKeptInRange() throws {
        let json = #"{"added":["schedule","cpu"],"scheduleDays":[0,2,8,-1],"scheduleStart":5000,"scheduleEnd":-3,"cpuPercent":500,"networkKBps":0,"graceMinutes":999}"#
        let t = try JSONDecoder().decode(TriggerSettings.self, from: Data(json.utf8))
        XCTAssertEqual(t.scheduleDays, [2])
        XCTAssertEqual([t.scheduleStart, t.scheduleEnd, t.cpuPercent, t.networkKBps, t.graceMinutes], [540, 1020, 50, 100, 2])
        _ = ScheduleText.summary(t) // used to crash on day 0 or 8
    }

    func testListWording() {
        XCTAssertEqual(TriggerEvaluator.list(["a"]), "a")
        XCTAssertEqual(TriggerEvaluator.list(["a", "b"]), "a and b")
        XCTAssertEqual(TriggerEvaluator.list(["a", "b", "c"]), "a, b and c")
    }
}

/// The parts that read the real Mac
final class SystemProbeTests: XCTestCase {
    func testFindsThisProcessAndSeesItWork() {
        let scanner = ProcessScanner()
        let name = ProcessInfo.processInfo.processName
        let start = Date()
        let first = scanner.scan(watching: [name, "no-such-command-taurine"], now: start)
        XCTAssertEqual(first[name]?.running, true)
        XCTAssertNil(first[name]?.busy, "nothing to compare with yet")
        XCTAssertEqual(first["no-such-command-taurine"]?.running, false)

        // Keep a core busy for a moment
        let until = Date().addingTimeInterval(0.6)
        var x = 0.0
        while Date() < until { x += sin(x) + 1 }
        XCTAssertGreaterThan(x, 0)
        let second = scanner.scan(watching: [name], now: Date())
        XCTAssertEqual(second[name]?.busy, true)
    }

    func testReadsCommandLines() {
        let arguments = ProcessScanner.arguments(of: getpid())
        XCTAssertFalse(arguments.isEmpty)
        XCTAssertTrue(arguments[0].hasSuffix(ProcessInfo.processInfo.processName) || arguments[0].contains("/"))
    }

    func testMetersReadSomething() {
        XCTAssertNotNil(NetworkMeter.totalBytes())
        let cpu = CPUMeter()
        XCTAssertNil(cpu.load(), "the first look has nothing to compare with")
        Thread.sleep(forTimeInterval: 0.2)
        let load = cpu.load()
        XCTAssertNotNil(load)
        XCTAssert((0...1).contains(load ?? -1))
        _ = PowerSource.read()
        _ = Displays.hasExternal
    }
}
