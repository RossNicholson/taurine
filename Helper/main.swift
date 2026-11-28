import Foundation

// TaurineHelper: runs as root under launchd, only for closed-lid mode.
//
// It does one thing: switch macOS's "never sleep" setting (`pmset -a
// disablesleep`) on and off when Taurine asks. To make sure a Mac is never left
// unable to sleep, it switches the setting off:
//   - when it starts (at login/startup, or after a crash), and
//   - as soon as the last connection from Taurine goes away (Taurine quit or
//     crashed).
// Only Taurine, signed by the same developer, may connect. It exits after a
// minute with nothing connected; launchd starts it again when needed.

enum Pmset {
    @discardableResult
    static func run(_ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @discardableResult
    static func setSleepDisabled(_ disabled: Bool) -> (Bool, String?) {
        let result = run(["-a", "disablesleep", disabled ? "1" : "0"])
        guard result.status == 0 else {
            let message = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return (false, message.isEmpty ? "pmset failed (\(result.status))" : message)
        }
        return (true, nil)
    }

    /// `pmset -g` lists "SleepDisabled 1" while sleep is switched off
    static var sleepDisabled: Bool {
        let output = run(["-g"]).output
        for line in output.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if fields.first == "SleepDisabled" { return fields.last == "1" }
        }
        return false
    }
}

final class Helper: NSObject, NSXPCListenerDelegate, TaurineHelperProtocol, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.rossnicholson.Taurine.Helper")
    private var connections = 0
    private var idleExit: DispatchWorkItem?
    /// The connections that want "never sleep" (more than one person can be
    /// logged in, each with Taurine): it stays on while any of them does
    private var wanting = Set<ObjectIdentifier>()

    func start() {
        // A fresh start means nobody has asked for "never sleep": undo any left over
        if Pmset.sleepDisabled { Pmset.setSleepDisabled(false) }
        queue.async { self.scheduleIdleExit() }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: TaurineHelperProtocol.self)
        connection.exportedObject = self
        let id = ObjectIdentifier(connection)
        connection.invalidationHandler = { [weak self] in self?.connectionEnded(id) }
        queue.sync {
            connections += 1
            idleExit?.cancel()
            idleExit = nil
        }
        connection.resume()
        return true
    }

    private func connectionEnded(_ id: ObjectIdentifier) {
        queue.async {
            self.connections = max(0, self.connections - 1)
            self.wanting.remove(id)
            // A Taurine went away: never leave the Mac unable to sleep for it
            if self.wanting.isEmpty, Pmset.sleepDisabled { Pmset.setSleepDisabled(false) }
            guard self.connections == 0 else { return }
            self.wanting = []
            self.scheduleIdleExit()
        }
    }

    private func scheduleIdleExit() {
        idleExit?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.connections == 0 else { return }
            exit(0)
        }
        idleExit = work
        queue.asyncAfter(deadline: .now() + 60, execute: work)
    }

    // MARK: - TaurineHelperProtocol

    func setSleepDisabled(_ disabled: Bool, reply: @escaping @Sendable (Bool, String?) -> Void) {
        // Which Taurine is asking: only known on the thread the request came in on
        guard let caller = NSXPCConnection.current().map(ObjectIdentifier.init) else {
            reply(false, "No connection")
            return
        }
        queue.async {
            if disabled { self.wanting.insert(caller) } else { self.wanting.remove(caller) }
            let wanted = !self.wanting.isEmpty
            guard wanted != Pmset.sleepDisabled else { reply(true, nil); return }
            let (ok, message) = Pmset.setSleepDisabled(wanted)
            reply(ok, message)
        }
    }

    func sleepDisabled(reply: @escaping @Sendable (Bool) -> Void) {
        queue.async { reply(Pmset.sleepDisabled) }
    }

    func version(reply: @escaping @Sendable (String) -> Void) {
        reply(HelperInfo.version)
    }
}

let helper = Helper()
helper.start()
let listener = NSXPCListener(machServiceName: HelperInfo.machService)
listener.setConnectionCodeSigningRequirement(HelperInfo.appRequirement)
listener.delegate = helper
listener.resume()
dispatchMain()
