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
        XCTAssertEqual(changes("set wait 3 minutes"), [.wait(3)])
        fails("set wait m5m")
        fails("set wait 5mmm")
        fails("set wait 1h")
        fails("set schedule weekdays 9-9")
        fails("set schedule weekdays 09:00-09:00")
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
            let request = TriggerRequest(changes: [change], key: "k")
            let url = Command.trigger(request).url
            XCTAssertEqual(Command(url: url), .trigger(request), url.absoluteString)
        }
        let together = TriggerRequest(changes: all, key: "secret")
        XCTAssertEqual(Command(url: Command.trigger(together).url), .trigger(together), "one link carries them all")

        func link(_ change: String, key: String? = "k") -> URL {
            var parts = URLComponents(string: "taurine://trigger")!
            parts.queryItems = (key.map { [URLQueryItem(name: "key", value: $0)] } ?? [])
                + [URLQueryItem(name: "reply", value: "r"), URLQueryItem(name: "change", value: change)]
            return parts.url!
        }
        XCTAssertNotNil(Command(url: link("do=wait&value=5")))
        XCTAssertNil(Command(url: link("do=wait&value=5", key: nil)), "needs the key")
        XCTAssertNil(Command(url: link("do=threshold&kind=cpu&value=500")))
        XCTAssertNil(Command(url: link("do=add&kind=teleporter")))
        XCTAssertNil(Command(url: link("do=schedule&days=9&start=0&end=0")))
        XCTAssertNil(Command(url: URL(string: "taurine://trigger?do=add&kind=power")!), "the 1.1.0 form isn't taken")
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
        t.apply(.add(.appOpen, [WatchedApp(bundleID: "com.apple.dt.xcode", name: "Xcode-beta").value]))
        XCTAssertEqual(t.openApps, [xcode], "the same app under another name isn't added twice")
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

    func testProblems() {
        var t = TriggerSettings()
        XCTAssertNotNil(t.problem(with: .setOn(.wifi, false)))
        XCTAssertNotNil(t.problem(with: .threshold(.cpu, 70)), "setting a trigger that isn't there")
        XCTAssertNotNil(t.problem(with: .onlyWhileWorking(false)))
        XCTAssertNotNil(t.problem(with: .schedule(days: [1], start: 0, end: 60)))
        XCTAssertNotNil(t.problem(with: .remove(.power, [])))
        XCTAssertNil(t.problem(with: .add(.power, [])))
        XCTAssertNil(t.problem(with: .wait(5)))
        t.apply(.add(.command, ["claude"]))
        XCTAssertNil(t.problem(with: .onlyWhileWorking(false)))
        XCTAssertNil(t.problem(with: .remove(.command, ["CLAUDE"])))
        XCTAssertEqual(t.problem(with: .remove(.command, ["make"])), "make isn't in the command trigger")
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
        let key = CLIKey.readOrMake()
        XCTAssertEqual(CLIKey.readOrMake(), key, "the key stays the same")
        XCTAssertGreaterThanOrEqual(key.count, 32)
        let mode = (try? FileManager.default.attributesOfItem(atPath: CLIKey.url.path))?[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600, "only this user can read the key")

        controller.perform(.trigger(TriggerRequest(changes: [.add(.command, ["claude"]), .onlyWhileWorking(false)], key: key)))
        XCTAssertEqual(prefs.triggers.commands, ["claude"])
        XCTAssertFalse(prefs.triggers.commandsOnlyWhenBusy)
        XCTAssertTrue(prefs.triggers.isOn(.command))

        // From a web page or another app: no key, no change
        controller.perform(.trigger(TriggerRequest(changes: [.add(.power, [])], key: "guessed")))
        XCTAssertFalse(prefs.triggers.added.contains(.power))

        // One bad change and none of them happen
        controller.perform(.trigger(TriggerRequest(changes: [.add(.power, []), .threshold(.cpu, 70)], key: key)))
        XCTAssertFalse(prefs.triggers.added.contains(.power))
        XCTAssertNotEqual(prefs.triggers.cpuPercent, 70)
    }
}
