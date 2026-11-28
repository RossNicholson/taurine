import XCTest
@testable import Taurine

@MainActor
final class ControllerTests: XCTestCase {
    private var prefs: Preferences!
    private var controller: AwakeController!
    private let suite = "TaurineControllerTests"

    override func setUp() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        prefs = Preferences(defaults: defaults)
        controller = AwakeController(prefs: prefs, power: .none)
    }

    override func tearDown() async throws {
        controller.stop()
        controller = nil
    }

    func testTimerHoldsTheAssertionsAndEnds() {
        let now = Date()
        XCTAssertFalse(controller.isAwake)
        XCTAssertEqual(controller.holdsAssertion.system, false)

        controller.start(.minutes(30), now: now)
        XCTAssertTrue(controller.isAwake)
        XCTAssertEqual(controller.timer?.ends, now.addingTimeInterval(1800))
        XCTAssertEqual(controller.holdsAssertion.system, true)
        XCTAssertEqual(controller.holdsAssertion.display, true, "the screen stays on by default")
        XCTAssertEqual(controller.timer?.fractionLeft(at: now.addingTimeInterval(900)) ?? 0, 0.5, accuracy: 0.001)

        var ended: [Reason]?
        controller.onTimerEnded = { ended = $0 }
        controller.checkTimer(now: now.addingTimeInterval(1799))
        XCTAssertNil(ended)
        controller.checkTimer(now: now.addingTimeInterval(1801))
        XCTAssertEqual(ended, [])
        XCTAssertFalse(controller.isAwake)
        XCTAssertEqual(controller.holdsAssertion.system, false)
    }

    func testScreenSetting() {
        prefs.keepScreenOn = false
        controller.start(.forever)
        XCTAssertEqual(controller.holdsAssertion.system, true)
        XCTAssertEqual(controller.holdsAssertion.display, false)
    }

    func testDefaultLengthAndToggle() {
        prefs.defaultLength = .hours(2)
        let now = Date()
        controller.toggle(now: now)
        XCTAssertEqual(controller.timer?.ends, now.addingTimeInterval(7200))
        controller.toggle(now: now)
        XCTAssertNil(controller.timer)
        prefs.defaultLength = .forever
        controller.start(now: now)
        XCTAssertNotNil(controller.timer)
        XCTAssertNil(controller.timer?.ends)
    }

    func testExtend() {
        let now = Date()
        controller.start(.minutes(10), now: now)
        controller.extend(by: 1800, now: now.addingTimeInterval(60))
        XCTAssertEqual(controller.timer?.ends, now.addingTimeInterval(600 + 1800))
        XCTAssertEqual(controller.timer?.fractionLeft(at: now.addingTimeInterval(60)), 1, "drains from full again")
        // Adding time with nothing running starts a timer
        controller.stop()
        controller.extend(by: 600, now: now)
        XCTAssertEqual(controller.timer?.ends, now.addingTimeInterval(600))
        // A timer with no end stays without one
        controller.start(.forever)
        controller.extend(by: 600)
        XCTAssertNil(controller.timer?.ends)
    }

    func testCommands() {
        let now = Date()
        controller.perform(.on(.hours(1)), now: now)
        XCTAssertEqual(controller.timer?.ends, now.addingTimeInterval(3600))
        controller.perform(.off, now: now)
        XCTAssertNil(controller.timer)
        controller.perform(.until(hour: 23, minute: 59), now: now)
        XCTAssertNotNil(controller.timer?.ends)
        controller.perform(.toggle, now: now)
        XCTAssertNil(controller.timer)
    }

    func testHoldsEndWithTheirProcess() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        controller.perform(.hold(pid: process.processIdentifier, label: "sleep 30"))
        XCTAssertEqual(controller.holds.map(\.label), ["sleep 30"])
        XCTAssertTrue(controller.isAwake)
        XCTAssertTrue(controller.isAutomatic)

        process.terminate()
        process.waitUntilExit()
        let gone = expectation(description: "hold released")
        func check() {
            if controller.holds.isEmpty { gone.fulfill() } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
            }
        }
        check()
        wait(for: [gone], timeout: 5)
        XCTAssertFalse(controller.isAwake)
    }

    func testHoldingAProcessThatsGoneDoesNothing() {
        controller.hold(pid: 999_999, label: "ghost")
        XCTAssertTrue(controller.holds.isEmpty)
    }

    func testLowBatteryStopsAndPauses() {
        let battery = { (percent: Int, onAC: Bool) in
            PowerSource(hasBattery: true, percent: percent, onAC: onAC, charging: onAC)
        }
        var message: String?
        controller.onAutoStop = { message = $0 }
        prefs.lowBatteryLevel = 20
        controller.updatePower(battery(50, false))
        controller.start(.forever)
        controller.setTriggerReasonsForTesting([Reason(source: .trigger(.cpu), text: "Mac busy")])
        XCTAssertEqual(controller.reasons.count, 2)

        controller.updatePower(battery(19, false))
        XCTAssertNil(controller.timer)
        XCTAssertTrue(controller.pausedForBattery)
        XCTAssertFalse(controller.isAwake, "triggers wait while the battery is low")
        XCTAssertNotNil(message)

        // Starting a timer while low is your call
        controller.start(.minutes(5))
        XCTAssertTrue(controller.isAwake)
        controller.stop()

        controller.updatePower(battery(19, true))
        XCTAssertFalse(controller.pausedForBattery)
        XCTAssertTrue(controller.isAwake)
    }

    func testLowBatteryRuleCanBeOff() {
        prefs.lowBatteryStop = false
        controller.start(.forever)
        controller.updatePower(PowerSource(hasBattery: true, percent: 5, onAC: false, charging: false))
        XCTAssertNotNil(controller.timer)
        XCTAssertFalse(controller.pausedForBattery)
    }

    func testUnpluggingStopsTheTimerWhenAsked() {
        let plugged = PowerSource(hasBattery: true, percent: 80, onAC: true, charging: true)
        let unplugged = PowerSource(hasBattery: true, percent: 80, onAC: false, charging: false)
        controller.updatePower(plugged)
        controller.start(.forever)
        controller.updatePower(unplugged)
        XCTAssertNotNil(controller.timer, "off by default")

        prefs.stopWhenUnplugged = true
        controller.updatePower(plugged)
        controller.updatePower(unplugged)
        XCTAssertNil(controller.timer)
    }

    func testStatsKeepTwoMonths() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))!
        let old = calendar.date(byAdding: .day, value: -70, to: now)!
        let recent = calendar.date(byAdding: .day, value: -3, to: now)!
        let pruned = Stats.pruned([Stats.day(of: old, calendar: calendar): 100, Stats.day(of: recent, calendar: calendar): 200],
                                  now: now, calendar: calendar)
        XCTAssertEqual(Array(pruned.values), [200])
        let week = Stats.lastDays(7, from: pruned, now: now, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week[3].seconds, 200)
        XCTAssertEqual(Stats.duration(3 * 3600 + 20 * 60), "3 h 20 min")
    }

    func testCountdownWording() {
        XCTAssertEqual(Countdown.clock(3725), "1:02:05")
        XCTAssertEqual(Countdown.clock(65), "1:05")
        XCTAssertEqual(Countdown.words(30), "less than a minute")
        XCTAssertEqual(Countdown.words(90 * 60), "1 h 30 min")
        XCTAssertEqual(Countdown.short(90 * 60), "1:30")
        XCTAssertEqual(Countdown.short(23 * 60), "23m")
    }

    func testMenuBarIconSteps() {
        XCTAssertEqual(MenuBarIcon.step(nil), -1)
        XCTAssertEqual(MenuBarIcon.step(1), MenuBarIcon.levels)
        XCTAssertEqual(MenuBarIcon.step(0.001), 1, "a drop left still shows")
        XCTAssertNotNil(MenuBarIcon.image(level: 0.5).cgImage(forProposedRect: nil, context: nil, hints: nil))
    }
}
