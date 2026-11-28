import XCTest
@testable import Taurine

final class TriggerCLITests: XCTestCase {
    private let xcode = WatchedApp(bundleID: "com.apple.dt.Xcode", name: "Xcode")

    private func parse(_ line: String) -> Result<[TriggerChange], TriggerCLI.Failure> {
        TriggerCLI.parse(line.split(separator: " ").map(String.init)) { name in
            ["xcode", "com.apple.dt.xcode", "xcode.app"].contains(name.lowercased()) ? self.xcode : nil
        }
    }

    private func changes(_ line: String, file: StaticString = #filePath, line number: UInt = #line) -> [TriggerChange] {
        switch parse(line) {
        case .success(let changes): return changes
        case .failure(let failure):
            XCTFail("\(line): \(failure.message)", file: file, line: number)
            return []
        }
    }

    private func fails(_ line: String, file: StaticString = #filePath, line number: UInt = #line) {
        if case .success(let changes) = parse(line) { XCTFail("\(line) gave \(changes)", file: file, line: number) }
    }

    func testAddAndRemove() {
        XCTAssertEqual(changes("add command claude make"), [.add(.command, ["claude", "make"])])
        XCTAssertEqual(changes("add commands"), [.add(.command, [])])
        XCTAssertEqual(changes("add app-open Xcode"), [.add(.appOpen, [xcode.value])])
        XCTAssertEqual(changes("add front com.apple.dt.Xcode"), [.add(.appFront, [xcode.value])])
        XCTAssertEqual(changes("add wifi Home"), [.add(.wifi, ["Home"])])
        XCTAssertEqual(changes("add power"), [.add(.power, [])])
        XCTAssertEqual(changes("add network 2MB/s"), [.add(.network, []), .threshold(.network, 2000)])
        XCTAssertEqual(changes("add cpu 70%"), [.add(.cpu, []), .threshold(.cpu, 70)])
        XCTAssertEqual(changes("add schedule weekdays 9-17"),
                       [.add(.schedule, []), .schedule(days: [2, 3, 4, 5, 6], start: 540, end: 1020)])
        XCTAssertEqual(changes("remove command make"), [.remove(.command, ["make"])])
        XCTAssertEqual(changes("remove app-open Xcode"), [.remove(.appOpen, ["com.apple.dt.Xcode"])])
        XCTAssertEqual(changes("remove app-open Gone"), [.remove(.appOpen, ["Gone"])], "uninstalled apps can be removed by name")
        XCTAssertEqual(changes("rm wifi"), [.remove(.wifi, [])])
        fails("add app-open NoSuchApp")
        fails("add teleporter")
        fails("add")
        fails("remove power now")
        fails("frobnicate command")
    }

    func testOnOffAndSettings() {
        XCTAssertEqual(changes("on command"), [.setOn(.command, true)])
        XCTAssertEqual(changes("off downloading"), [.setOn(.network, false)])
        XCTAssertEqual(changes("set command always"), [.onlyWhileWorking(false)])
        XCTAssertEqual(changes("set command working"), [.onlyWhileWorking(true)])
        XCTAssertEqual(changes("set network 500"), [.threshold(.network, 500)])
        XCTAssertEqual(changes("set network 1.5mb"), [.threshold(.network, 1500)])
        XCTAssertEqual(changes("set cpu 25"), [.threshold(.cpu, 25)])
        XCTAssertEqual(changes("set wait 5"), [.wait(5)])
        XCTAssertEqual(changes("set wait 10min"), [.wait(10)])
        XCTAssertEqual(changes("set schedule mon,wed,fri 08:30-12:00"), [.schedule(days: [2, 4, 6], start: 510, end: 720)])
        XCTAssertEqual(changes("set schedule daily 22:00-06:00"), [.schedule(days: Set(1...7), start: 1320, end: 360)])
        XCTAssertEqual(changes("set schedule weekends all-day"), [.schedule(days: [1, 7], start: 0, end: 0)])
        fails("set command sometimes")
        fails("set cpu 0")
        fails("set cpu 150")
        fails("set network fast")
        fails("set wait forever")
        fails("set power on")
        fails("set schedule someday 9-17")
        fails("set schedule weekdays 9")
        fails("set")
    }

    func testDays() {
        XCTAssertEqual(TriggerCLI.days("mon-fri"), [2, 3, 4, 5, 6])
        XCTAssertEqual(TriggerCLI.days("fri-mon"), [6, 7, 1, 2])
        XCTAssertEqual(TriggerCLI.days("sat-sun"), [7, 1])
        XCTAssertEqual(TriggerCLI.days("tuesday,thursday"), [3, 5])
        XCTAssertEqual(TriggerCLI.days("mon-wed,sat"), [2, 3, 4, 7])
        XCTAssertNil(TriggerCLI.days("blursday"))
        XCTAssertEqual(TriggerCLI.rate("200"), 200)
        XCTAssertEqual(TriggerCLI.rate("2MB/s"), 2000)
        XCTAssertNil(TriggerCLI.rate("0"))
    }

    func testChangesTravelAsLinks() {
        let all: [TriggerChange] = [
            .add(.command, ["claude", "make release"]), .add(.appOpen, [xcode.value]), .add(.power, []),
            .remove(.wifi, ["Home & Away"]), .remove(.schedule, []), .setOn(.cpu, false), .setOn(.display, true),
            .onlyWhileWorking(false), .onlyWhileWorking(true), .threshold(.network, 1500), .threshold(.cpu, 70),
            .schedule(days: [1, 7], start: 0, end: 0), .schedule(days: [2, 3], start: 1320, end: 360), .wait(5),
        ]
        for change in all {
            let url = Command.trigger(change).url
            XCTAssertEqual(Command(url: url), .trigger(change), url.absoluteString)
        }
        XCTAssertNil(Command(url: URL(string: "taurine://trigger?do=threshold&kind=cpu&value=500")!))
        XCTAssertNil(Command(url: URL(string: "taurine://trigger?do=add&kind=teleporter")!))
        XCTAssertNil(Command(url: URL(string: "taurine://trigger?do=schedule&days=9&start=0&end=0")!))
    }

    func testApplyingChanges() {
        var t = TriggerSettings()
        t.apply(.add(.command, ["claude", "make"]))
        t.apply(.add(.command, ["Claude", "brew"]))
        XCTAssertEqual(t.commands, ["claude", "make", "brew"], "no duplicates, any case")
        XCTAssertTrue(t.isOn(.command))
        t.apply(.remove(.command, ["MAKE"]))
        XCTAssertEqual(t.commands, ["claude", "brew"])

        t.apply(.add(.appOpen, [xcode.value, xcode.value]))
        XCTAssertEqual(t.openApps, [xcode])
        t.apply(.remove(.appOpen, ["xcode"]))
        XCTAssertTrue(t.openApps.isEmpty)
        XCTAssertTrue(t.added.contains(.appOpen), "taking out apps leaves the trigger")

        t.apply(.setOn(.command, false))
        XCTAssertFalse(t.isOn(.command))
        t.apply(.add(.command, []))
        XCTAssertTrue(t.isOn(.command), "adding switches it back on")

        t.apply(.onlyWhileWorking(false))
        XCTAssertFalse(t.commandsOnlyWhenBusy)
        t.apply(.threshold(.network, 250))
        t.apply(.threshold(.cpu, 80))
        t.apply(.wait(5))
        t.apply(.schedule(days: [1, 7], start: 600, end: 960))
        XCTAssertEqual([t.networkKBps, t.cpuPercent, t.graceMinutes, t.scheduleStart, t.scheduleEnd], [250, 80, 5, 600, 960])
        XCTAssertEqual(t.scheduleDays, [1, 7])

        t.apply(.remove(.command, []))
        XCTAssertFalse(t.added.contains(.command))
    }

    func testSetupWording() {
        var t = TriggerSettings()
        t.commands = ["claude"]
        XCTAssertEqual(t.setup(of: .command), "claude (only while working)")
        t.commandsOnlyWhenBusy = false
        XCTAssertEqual(t.setup(of: .command), "claude (while running)")
        t.networkKBps = 2000
        XCTAssertEqual(t.setup(of: .network), "over 2.0 MB/s")
        XCTAssertEqual(t.setup(of: .schedule), "Weekdays 09:00 to 17:00")
        XCTAssertEqual(TriggerSettings.options([1, 2, 5, 10], with: 3), [1, 2, 3, 5, 10])
        XCTAssertEqual(TriggerSettings.options([1, 2, 5, 10], with: 5), [1, 2, 5, 10])
        for kind in TriggerKind.allCases { XCTAssertEqual(TriggerKind(cliName: kind.cliName), kind) }
    }
}

@MainActor
final class TriggerCommandControllerTests: XCTestCase {
    func testTheAppAppliesTriggerCommands() {
        let suite = "TaurineTriggerCommandTests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let prefs = Preferences(defaults: defaults)
        let controller = AwakeController(prefs: prefs, power: .none)
        controller.perform(.trigger(.add(.command, ["claude"])))
        controller.perform(.trigger(.onlyWhileWorking(false)))
        XCTAssertEqual(prefs.triggers.commands, ["claude"])
        XCTAssertFalse(prefs.triggers.commandsOnlyWhenBusy)
        XCTAssertTrue(prefs.triggers.isOn(.command))
    }
}
