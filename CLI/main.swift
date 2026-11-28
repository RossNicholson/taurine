import AppKit
import Foundation

// taurine: the command line side of Taurine. It tells the app what to do with
// taurine:// links (starting the app in the background if it isn't running)
// and reads back what the app is doing from its status file.

let usage = """
taurine: keep your Mac awake from the command line (Taurine must be installed)

  taurine                     what Taurine is doing now
  taurine on [length]         stay awake (default length from Settings)
  taurine 2h                  stay awake for a while: 90 (minutes), 45m, 2h, 1h30m
  taurine forever             stay awake until you turn it off
  taurine until 18:30         stay awake until a time: 18:30, 6pm, 6:30pm
  taurine off                 stop (automatic triggers keep working)
  taurine toggle              on if it's off, off if it's on
  taurine while <command>     run a command and stay awake until it ends,
                              e.g. taurine while make release
  taurine wait <pid>          stay awake until a process ends
  taurine status [--json]     what Taurine is doing now

Triggers: keep it awake by itself
  taurine triggers [--json]               list them, and what they're doing now
  taurine trigger add <kind> [what…]      add one, or add to it
  taurine trigger remove <kind> [what…]   take some out, or the whole trigger
  taurine trigger on|off <kind>           switch one on or off
  taurine trigger set <kind> <value>      change a setting

  Kinds and what they take:
    command    commands by name           taurine trigger add command claude make
               always | working           taurine trigger set command always
    app-open   apps by name or bundle ID  taurine trigger add app-open Xcode
    app-front  the same, while in front   taurine trigger add app-front Keynote
    network    speed (default 100 KB/s)   taurine trigger add network 2MB/s
    cpu        percent busy (50)          taurine trigger set cpu 70
    power      on the charger             taurine trigger add power
    wifi       network names              taurine trigger add wifi Home
    display    an external display        taurine trigger add display
    schedule   days and hours             taurine trigger add schedule weekdays 9-17
  taurine trigger set wait 5              minutes commands, downloads and a busy
                                          Mac wait before letting go

"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("taurine: \(message)\n".utf8))
    exit(code)
}

/// The Taurine.app this tool is inside (Homebrew's `taurine` is a link to
/// Contents/Helpers/taurine), so it talks to its own copy of the app
let ownApp: URL? = {
    // Not argv[0]: that's only what was typed ("taurine") when it's found on the PATH
    guard let me = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let app = me.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app", Bundle(url: app)?.bundleIdentifier == Command.appBundleID else { return nil }
    return app
}()

/// Sends a command to the app, starting it in the background if needed.
/// With `fatal` false it warns instead of exiting, and says whether it worked.
@discardableResult
func send(_ command: Command, fatal: Bool = true) -> Bool {
    func problem(_ message: String) -> Bool {
        if fatal { fail(message) }
        FileHandle.standardError.write(Data("taurine: \(message)\n".utf8))
        return false
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var failure: Error?
    guard let app = ownApp ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Command.appBundleID) else {
        return problem("Taurine isn't installed. Get it with: brew install --cask rossnicholson/tap/taurine")
    }
    NSWorkspace.shared.open([command.url], withApplicationAt: app, configuration: configuration) { _, error in
        failure = error
        done.signal()
    }
    if done.wait(timeout: .now() + 15) == .timedOut { return problem("Taurine didn't answer") }
    if let failure { return problem("couldn't reach Taurine: \(failure.localizedDescription)") }
    return true
}

func appIsRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: Command.appBundleID).isEmpty
}

/// The status before a command, to wait for the app's answer after it
nonisolated(unsafe) var lastSeen = StatusFile.read()?.writeID

/// Waits a moment for the app to write its status after a command
func waitForStatus() -> StatusFile? {
    for _ in 0..<40 {
        if let status = StatusFile.read(), status.writeID != nil, status.writeID != lastSeen {
            lastSeen = status.writeID
            return status
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return StatusFile.read()
}

// MARK: - Triggers

/// Finds an installed app by bundle ID, or by its name as Finder shows it
func resolveApp(_ name: String) -> WatchedApp? {
    if name.contains("."), !name.lowercased().hasSuffix(".app"),
       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
        return WatchedApp(bundleURL: url)
    }
    let wanted = (name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name).lowercased()
    if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName?.lowercased() == wanted }),
       let url = running.bundleURL {
        return WatchedApp(bundleURL: url)
    }
    // The app folders, and one level of folders inside them (Adobe, Setapp…)
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var apps: [URL] = []
    for folder in ["/Applications", "/System/Applications", "\(home)/Applications"] {
        let top = URL(fileURLWithPath: folder)
        guard let items = try? FileManager.default.contentsOfDirectory(at: top, includingPropertiesForKeys: nil) else { continue }
        for item in items {
            if item.pathExtension == "app" { apps.append(item); continue }
            let inside = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
            apps += inside.filter { $0.pathExtension == "app" }
        }
    }
    if let byFile = apps.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == wanted }) {
        return WatchedApp(bundleURL: byFile)
    }
    for url in apps {
        if let app = WatchedApp(bundleURL: url), app.name.lowercased() == wanted { return app }
    }
    return nil
}

/// `taurine triggers --json`: kinds by their command-line names throughout
struct TriggerJSON: Encodable {
    struct App: Encodable { let name: String; let bundleID: String }
    struct Item: Encodable {
        let kind: String
        let on: Bool
        let setup: String
        var now: String? = nil
        var commands: [String]? = nil
        var onlyWhileWorking: Bool? = nil
        var apps: [App]? = nil
        var networks: [String]? = nil
        var kbps: Int? = nil
        var percent: Int? = nil
        var days: [String]? = nil
        var from: String? = nil
        var to: String? = nil
    }
    let triggers: [Item]
    let waitMinutes: Int

    init(_ t: TriggerSettings, now: [String: String]) {
        let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        triggers = t.added.map { kind in
            var item = Item(kind: kind.cliName, on: t.isOn(kind), setup: t.setup(of: kind), now: now[kind.cliName])
            switch kind {
            case .command: item.commands = t.commands; item.onlyWhileWorking = t.commandsOnlyWhenBusy
            case .appOpen: item.apps = t.openApps.map { App(name: $0.name, bundleID: $0.bundleID) }
            case .appFront: item.apps = t.frontApps.map { App(name: $0.name, bundleID: $0.bundleID) }
            case .wifi: item.networks = t.wifiNetworks
            case .network: item.kbps = t.networkKBps
            case .cpu: item.percent = t.cpuPercent
            case .schedule:
                item.days = t.scheduleDays.sorted { (($0 + 5) % 7) < (($1 + 5) % 7) }.map { dayNames[$0 - 1] }
                item.from = ScheduleText.time(t.scheduleStart)
                item.to = ScheduleText.time(t.scheduleEnd)
            case .power, .display: break
            }
            return item
        }
        waitMinutes = t.graceMinutes
    }
}

func printTriggers(_ status: StatusFile?, json: Bool) {
    guard let status, let triggers = status.triggers else {
        fail(appIsRunning() ? "Taurine didn't answer. Try again in a moment."
                            : "Taurine isn't running. Open it, or run: taurine trigger add …")
    }
    let now = status.triggersNow ?? [:]
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(TriggerJSON(triggers, now: now)) {
            print(String(decoding: data, as: UTF8.self))
        }
        return
    }
    guard !triggers.added.isEmpty else {
        print("No triggers yet. Add one, e.g.: taurine trigger add command claude")
        return
    }
    let width = triggers.added.map(\.cliName.count).max() ?? 0
    for kind in triggers.added {
        let name = kind.cliName.padding(toLength: width, withPad: " ", startingAt: 0)
        let state = triggers.isOn(kind) ? "on " : "off"
        print("\(state)  \(name)  \(triggers.setup(of: kind))")
        if let text = now[kind.cliName] { print(String(repeating: " ", count: width + 7) + "now: " + text) }
    }
    if triggers.added.contains(where: \.hasGrace) {
        print("Commands, downloads and a busy Mac wait \(triggers.graceMinutes) min before letting go.")
    }
}

func runTrigger(_ arguments: [String]) -> Never {
    guard !arguments.isEmpty else {
        printTriggers(StatusFile.read(), json: false)
        exit(0)
    }
    switch TriggerCLI.parse(arguments, resolveApp: resolveApp) {
    case .failure(let failure):
        fail(failure.message)
    case .success(let changes):
        // All the changes go in one request; the app checks them against its
        // real settings and answers with this request's reply ID
        let request = TriggerRequest(changes: changes, key: CLIKey.readOrMake())
        send(.trigger(request))
        for _ in 0..<100 {
            if let status = StatusFile.read(), status.answered == request.reply {
                if let refused = status.refused { fail(refused) }
                printTriggers(status, json: false)
                exit(0)
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        fail("Taurine didn't answer. Check with: taurine triggers")
    }
}

func describe(_ status: StatusFile?) -> String {
    guard appIsRunning() else { return "Taurine isn't running." }
    guard let status else { return "Taurine is running." }
    // A timer started after the pause ("Keep awake anyway") still counts
    if status.pausedForBattery && !status.awake { return "Paused: the battery is low." }
    guard status.awake else { return "Not keeping your Mac awake." }
    var lines: [String] = []
    if let until = status.until {
        let left = max(0, Int(until.timeIntervalSinceNow.rounded()))
        let time = DateFormatter.localizedString(from: until, dateStyle: .none, timeStyle: .short)
        lines.append("Awake until \(time) (\(Length.seconds(max(left, 1)).label) left).")
    } else if status.forever {
        lines.append("Awake until you turn it off.")
    }
    let others = status.reasons.filter { $0 != "Timer" && $0 != "Until you stop it" }
    if !others.isEmpty {
        lines.append((lines.isEmpty ? "Awake: " : "Also: ") + others.joined(separator: ", ") + ".")
    }
    if lines.isEmpty { lines.append("Awake.") }
    return lines.joined(separator: "\n")
}

func printStatus(json: Bool, waiting: Bool = false) {
    let status = waiting ? waitForStatus() : StatusFile.read()
    if json {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if appIsRunning(), let status, let data = try? encoder.encode(status) {
            print(String(decoding: data, as: UTF8.self))
        } else {
            print(#"{"running": false}"#)
        }
    } else {
        print(describe(status))
    }
}

/// Runs `arguments` as a child process in this terminal (same process group,
/// so it gets the keyboard and Ctrl-C), keeping the Mac awake until it ends.
/// Exits with its exit code.
func runWhile(_ arguments: [String]) -> Never {
    // Ctrl-C reaches the child through the terminal's process group; ignore
    // it here so we stay to pass its exit code on. The child gets the
    // default handlers back (POSIX_SPAWN_SETSIGDEF).
    signal(SIGINT, SIG_IGN)
    signal(SIGQUIT, SIG_IGN)
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    var defaults = sigset_t()
    sigemptyset(&defaults)
    sigaddset(&defaults, SIGINT)
    sigaddset(&defaults, SIGQUIT)
    posix_spawnattr_setsigdefault(&attributes, &defaults)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF))

    var pid: pid_t = 0
    let argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    let result = posix_spawnp(&pid, arguments[0], nil, &attributes, argv, environ)
    guard result == 0 else {
        fail("couldn't run \(arguments[0]): \(String(cString: strerror(result)))", code: 127)
    }
    let label = ([URL(fileURLWithPath: arguments[0]).lastPathComponent] + arguments.dropFirst().prefix(2))
        .joined(separator: " ")
    // The command is running now, so never exit early: if Taurine can't be
    // reached, say so and carry on waiting, keeping its exit code
    if !send(.hold(pid: pid, label: label), fatal: false) {
        FileHandle.standardError.write(Data("taurine: \(arguments[0]) carries on, but this Mac may sleep\n".utf8))
    }
    func appPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Command.appBundleID).first?.processIdentifier
    }
    var heldBy = appPID()

    var status: Int32 = 0
    var checks = 0
    while true {
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid { break }
        if result == -1 && errno != EINTR { break }
        usleep(200_000)
        checks += 1
        // Every few seconds: if Taurine restarted (an update, a crash), it
        // forgot the hold, so tell it again
        if checks % 25 == 0, let now = appPID(), now != heldBy {
            heldBy = now
            send(.hold(pid: pid, label: label), fatal: false)
        }
    }
    // The app notices the process end by itself; this just makes it immediate
    send(.release(pid: pid), fatal: false)
    let signalled = status & 0x7f
    if signalled != 0 && signalled != 0x7f { exit(128 + signalled) }
    exit((status >> 8) & 0xff)
}

// MARK: - Arguments

var arguments = Array(CommandLine.arguments.dropFirst())

guard let verb = arguments.first?.lowercased() else {
    printStatus(json: false)
    exit(0)
}
arguments.removeFirst()

switch verb {
case "-h", "--help", "help":
    print(usage, terminator: "")
case "status", "-s":
    printStatus(json: arguments.contains("--json"))
case "on", "start":
    if arguments.isEmpty {
        send(.on(nil))
    } else {
        let text = arguments.joined()
        if let length = Length(text) {
            send(.on(length))
        } else {
            fail("can't read \"\(text)\" as a length. Try 45m, 2h, 1h30m or forever.")
        }
    }
    printStatus(json: false, waiting: true)
case "forever":
    send(.on(.forever))
    printStatus(json: false, waiting: true)
case "until":
    guard let clock = ClockTime(arguments.joined()) else {
        fail("can't read \"\(arguments.joined(separator: " "))\" as a time. Try 18:30 or 6:30pm.")
    }
    send(.until(hour: clock.hour, minute: clock.minute))
    printStatus(json: false, waiting: true)
case "off", "stop":
    send(.off)
    printStatus(json: false, waiting: true)
case "toggle":
    send(.toggle)
    printStatus(json: false, waiting: true)
case "while", "run":
    if arguments.first == "--" { arguments.removeFirst() }
    guard !arguments.isEmpty else { fail("say which command to run, e.g. taurine while make") }
    runWhile(arguments)
case "triggers":
    printTriggers(StatusFile.read(), json: arguments.contains("--json"))
case "trigger":
    runTrigger(arguments)
case "wait":
    guard let pid = arguments.first.flatMap(Int32.init), pid > 0 else { fail("say which process, e.g. taurine wait 1234") }
    guard kill(pid, 0) == 0 || errno == EPERM else { fail("there's no process \(pid)") }
    send(.hold(pid: pid, label: "pid \(pid)"))
    print("Keeping your Mac awake until process \(pid) ends.")
default:
    // `taurine 2h` is `taurine on 2h`
    if let length = Length(([verb] + arguments).joined()) {
        send(.on(length))
        printStatus(json: false, waiting: true)
    } else {
        FileHandle.standardError.write(Data(usage.utf8))
        fail("unknown command \"\(verb)\"")
    }
}
