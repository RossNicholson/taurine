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

"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("taurine: \(message)\n".utf8))
    exit(code)
}

/// Sends a command to the app, starting it in the background if needed
func send(_ command: Command) {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var failure: Error?
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Command.appBundleID) else {
        fail("Taurine isn't installed. Get it with: brew install --cask rossnicholson/tap/taurine")
    }
    NSWorkspace.shared.open([command.url], withApplicationAt: app, configuration: configuration) { _, error in
        failure = error
        done.signal()
    }
    if done.wait(timeout: .now() + 15) == .timedOut { fail("Taurine didn't answer") }
    if let failure { fail("couldn't reach Taurine: \(failure.localizedDescription)") }
}

func appIsRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: Command.appBundleID).isEmpty
}

/// The status before a command, to wait for the app's answer after it
let before = StatusFile.read()?.writeID

/// Waits a moment for the app to write its status after a command
func waitForStatus() -> StatusFile? {
    for _ in 0..<40 {
        if let status = StatusFile.read(), status.writeID != nil, status.writeID != before { return status }
        Thread.sleep(forTimeInterval: 0.1)
    }
    return StatusFile.read()
}

func describe(_ status: StatusFile?) -> String {
    guard appIsRunning() else { return "Taurine isn't running." }
    guard let status else { return "Taurine is running." }
    if status.pausedForBattery { return "Paused: the battery is low." }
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
    send(.hold(pid: pid, label: label))

    var status: Int32 = 0
    while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
    // The app notices the process end by itself; this just makes it immediate
    send(.release(pid: pid))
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
