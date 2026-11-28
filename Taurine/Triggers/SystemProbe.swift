import AppKit
import CoreGraphics
import CoreWLAN
import Darwin

/// Reads what the triggers need from the Mac. Only what an active trigger
/// uses is read, every few seconds.
@MainActor
final class SystemProbe {
    private let processes = ProcessScanner()
    private let network = NetworkMeter()
    private let cpu = CPUMeter()

    func snapshot(for settings: TriggerSettings, power: PowerSource, now: Date = Date()) -> SystemSnapshot {
        var snapshot = SystemSnapshot(now: now, power: power)
        if settings.isOn(.command), !settings.commands.isEmpty {
            snapshot.commands = processes.scan(watching: settings.commands, now: now)
        }
        if settings.isOn(.appOpen) {
            snapshot.runningApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
        if settings.isOn(.appFront) {
            snapshot.frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
        if settings.isOn(.network) {
            snapshot.networkBytesPerSecond = network.bytesPerSecond(now: now)
        }
        if settings.isOn(.cpu) {
            snapshot.cpuLoad = cpu.load()
        }
        if settings.isOn(.wifi) {
            snapshot.wifi = WiFi.currentNetwork
        }
        if settings.isOn(.display) {
            snapshot.externalDisplay = Displays.hasExternal
        }
        return snapshot
    }

    /// For the trigger editors' live readouts
    func liveNetwork() -> Double? { network.bytesPerSecond(now: Date()) }
    func liveCPU() -> Double? { cpu.load() }
}

// MARK: - Processes

/// Finds watched commands among the running processes, and whether they (or
/// anything they started) are using the processor.
final class ProcessScanner {
    private struct Info {
        let pid: pid_t
        let ppid: pid_t
        let names: [String]
    }

    /// Watched name → processor time used by its processes, at the last look
    private var lastTime: [String: UInt64] = [:]
    private var lastLook: Date?
    /// A watched command counts as busy above this share of one core
    static let busyShare = 0.01

    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    /// Programs that run scripts: for these the script's name counts too
    /// (`brew` is a bash script, so the process is bash running brew.sh)
    private static let interpreters: Set<String> = ["bash", "sh", "zsh", "dash", "fish", "ruby", "perl", "node", "deno", "bun",
                                                    "python", "python3", "env"]

    func scan(watching names: [String], now: Date) -> [String: CommandState] {
        let all = Self.processes()
        var children: [pid_t: [pid_t]] = [:]
        for process in all { children[process.ppid, default: []].append(process.pid) }

        let elapsed = lastLook.map { now.timeIntervalSince($0) }
        lastLook = now
        var result: [String: CommandState] = [:]
        var times: [String: UInt64] = [:]
        for name in names {
            let wanted = name.lowercased()
            let roots = all.filter { $0.names.contains(wanted) }.map(\.pid)
            guard !roots.isEmpty else {
                result[name] = CommandState(running: false, busy: false)
                continue
            }
            // The command and everything under it, e.g. Claude Code's tool runs
            var tree = Set<pid_t>()
            var queue = roots
            while let pid = queue.popLast() {
                guard tree.insert(pid).inserted else { continue }
                queue.append(contentsOf: children[pid] ?? [])
            }
            let readings = tree.map(Self.cpuTime)
            let time = readings.reduce(UInt64(0)) { $0 &+ ($1 ?? 0) }
            times[wanted] = time
            var busy: Bool?
            if readings.contains(nil) {
                // Another user's process (run with sudo): its time can't be
                // read, so don't call it idle
                busy = true
            } else if let elapsed, elapsed > 0, let previous = lastTime[wanted] {
                // Processes that ended take their time with them: never below zero
                let used = time > previous ? Double(time - previous) / 1e9 : 0
                busy = used / elapsed >= Self.busyShare
            }
            result[name] = CommandState(running: true, busy: busy)
        }
        lastTime = times
        return result
    }

    /// Processor time a process has used, in nanoseconds
    private static func cpuTime(_ pid: pid_t) -> UInt64? {
        var usage = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        // Gone since the list was made: nothing to add. Not allowed: unknown
        guard status == 0 else { return errno == ESRCH ? 0 : nil }
        // With the time of children it has reaped: when a child ends, its time
        // moves to its parent instead of vanishing from the sum
        let ticks = usage.ri_user_time &+ usage.ri_system_time &+ usage.ri_child_user_time &+ usage.ri_child_system_time
        return ticks &* timebase.numer / timebase.denom
    }

    /// Every process we can see: its parent and the names it goes by
    private static func processes() -> [Info] {
        var count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        count = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
        }
        guard count > 0 else { return [] }
        var list: [Info] = []
        list.reserveCapacity(Int(count))
        for pid in pids.prefix(Int(count)) where pid > 0 {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { continue }
            var names = Set<String>()
            let comm = withUnsafeBytes(of: info.pbi_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let long = withUnsafeBytes(of: info.pbi_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            for name in [comm, long] where !name.isEmpty { names.insert(name.lowercased()) }
            if let path = path(of: pid) { names.insert((path as NSString).lastPathComponent.lowercased()) }
            if names.contains(where: interpreters.contains) || names.contains(where: { $0.hasPrefix("python") }) {
                // The first few arguments' names, without extensions: brew.sh → brew
                for argument in arguments(of: pid).prefix(4) where !argument.hasPrefix("-") {
                    let base = ((argument as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
                    if !base.isEmpty { names.insert(base) }
                }
            }
            list.append(Info(pid: pid, ppid: pid_t(info.pbi_ppid), names: Array(names)))
        }
        return list
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The process's command line (argv), via KERN_PROCARGS2
    static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        // Skip the executable path and the padding after it
        while index < size && buffer[index] != 0 { index += 1 }
        while index < size && buffer[index] == 0 { index += 1 }
        var arguments: [String] = []
        while arguments.count < Int(argc) && index < size {
            let start = index
            while index < size && buffer[index] != 0 { index += 1 }
            arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }
}

// MARK: - Network

/// Bytes a second in and out over Wi-Fi and Ethernet (the en interfaces, so a
/// VPN's tunnel isn't counted twice)
final class NetworkMeter {
    private var last: (bytes: [UInt16: UInt64], date: Date)?

    func bytesPerSecond(now: Date) -> Double? {
        guard let bytes = Self.bytesByInterface() else { return nil }
        defer { last = (bytes, now) }
        guard let last, now > last.date else { return nil }
        let seconds = now.timeIntervalSince(last.date)
        guard seconds > 0.2 else { return 0 }
        // Each interface on its own: one that just appeared (a dock's Ethernet)
        // brings its old count, and one that reset counts from zero; neither
        // is a burst of traffic
        var moved: UInt64 = 0
        for (index, now) in bytes {
            if let before = last.bytes[index], now >= before { moved &+= now - before }
        }
        return Double(moved) / seconds
    }

    static func totalBytes() -> UInt64? {
        bytesByInterface().map { $0.values.reduce(0, &+) }
    }

    /// Bytes in and out so far on each en interface, by interface index
    static func bytesByInterface() -> [UInt16: UInt64]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return nil }
        var total: [UInt16: UInt64] = [:]
        var offset = 0
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= size {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= size {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil,
                       name.prefix(2) == [CChar(UInt8(ascii: "e")), CChar(UInt8(ascii: "n"))] {
                        total[message.ifm_index, default: 0] &+= message.ifm_data.ifi_ibytes &+ message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return total
    }
}

// MARK: - Processor

/// How busy the whole processor is, between one look and the next
final class CPUMeter {
    private var last: (busy: UInt64, total: UInt64)?

    func load() -> Double? {
        guard let ticks = Self.ticks() else { return nil }
        defer { last = ticks }
        guard let last, ticks.total > last.total else { return nil }
        return Double(ticks.busy &- last.busy) / Double(ticks.total - last.total)
    }

    private static func ticks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + nice + idle)
    }
}

// MARK: - Wi-Fi and displays

enum WiFi {
    /// The Wi-Fi network's name. macOS only tells apps allowed to use Location.
    static var currentNetwork: String? {
        CWWiFiClient.shared().interface()?.ssid()
    }

    /// Whether this Mac has Wi-Fi at all
    static var hasInterface: Bool {
        !(CWWiFiClient.shared().interfaces() ?? []).isEmpty
    }
}

enum Displays {
    /// A display that isn't the MacBook's own screen is connected
    static var hasExternal: Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }
}
