import Foundation

/// Reads `taurine trigger …` into changes for the app. Shared so it can be tested.
///
///     taurine trigger add command claude make      add commands (and the trigger)
///     taurine trigger add app-open Xcode           apps by name or bundle ID
///     taurine trigger add network 200              with a setting: KB/s, % busy
///     taurine trigger add schedule weekdays 9-17
///     taurine trigger remove command make          take some out
///     taurine trigger remove wifi                  or the whole trigger
///     taurine trigger on|off command
///     taurine trigger set command always|working
///     taurine trigger set network 1MB/s | cpu 60 | wait 5 | schedule mon-fri 09:00-17:30
enum TriggerCLI {
    struct Failure: Error, Equatable {
        let message: String
        init(_ message: String) { self.message = message }
    }

    static let kindNames = TriggerKind.allCases.map(\.cliName).joined(separator: ", ")

    /// - Parameter resolveApp: finds an installed app by name or bundle ID
    static func parse(_ args: [String], resolveApp: (String) -> WatchedApp?) -> Result<[TriggerChange], Failure> {
        guard let verb = args.first?.lowercased() else { return .failure(Failure("Say what to do: add, remove, on, off or set.")) }
        let rest = Array(args.dropFirst())
        func kind() -> Result<TriggerKind, Failure> {
            guard let name = rest.first else { return .failure(Failure("Which trigger? One of: \(kindNames).")) }
            guard let kind = TriggerKind(cliName: name) else {
                return .failure(Failure("There's no \"\(name)\" trigger. Try one of: \(kindNames)."))
            }
            return .success(kind)
        }
        let values = Array(rest.dropFirst())

        switch verb {
        case "add":
            return kind().flatMap { kind in
                if kind.hasList {
                    return listValues(kind, values, resolveApp: resolveApp).map { [.add(kind, $0)] }
                }
                if values.isEmpty { return .success([.add(kind, [])]) }
                return setting(kind, values).map { [.add(kind, [])] + $0 }
            }
        case "remove", "rm", "delete":
            return kind().flatMap { kind in
                guard kind.hasList, !values.isEmpty else {
                    return values.isEmpty ? .success([.remove(kind, [])])
                        : .failure(Failure("\(kind.cliName) has nothing to take out: use taurine trigger remove \(kind.cliName)"))
                }
                // Apps that aren't installed any more can still be taken out by name
                let names = values.map { value in
                    (kind == .appOpen || kind == .appFront) ? (resolveApp(value)?.bundleID ?? value) : value
                }
                return .success([.remove(kind, names)])
            }
        case "on", "off":
            return kind().map { [.setOn($0, verb == "on")] }
        case "set":
            guard let name = rest.first?.lowercased() else {
                return .failure(Failure("Set what? command, network, cpu, schedule or wait."))
            }
            if name == "wait" { return wait(values).map { [$0] } }
            return kind().flatMap { kind in
                guard !values.isEmpty else { return .failure(Failure("Set \(kind.cliName) to what?")) }
                return setting(kind, values)
            }
        default:
            return .failure(Failure("Unknown: \"\(verb)\". Use add, remove, on, off or set."))
        }
    }

    // MARK: - Pieces

    private static func listValues(_ kind: TriggerKind, _ values: [String],
                                   resolveApp: (String) -> WatchedApp?) -> Result<[String], Failure> {
        guard kind == .appOpen || kind == .appFront else {
            return .success(values.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
        var found: [String] = []
        for name in values {
            guard let app = resolveApp(name) else {
                return .failure(Failure("Couldn't find an app called \"\(name)\". Use its name as in Finder, or its bundle ID."))
            }
            found.append(app.value)
        }
        return .success(found)
    }

    private static func setting(_ kind: TriggerKind, _ values: [String]) -> Result<[TriggerChange], Failure> {
        switch kind {
        case .command:
            switch values[0].lowercased() {
            case "always", "running", "any": return .success([.onlyWhileWorking(false)])
            case "working", "busy", "only-working": return .success([.onlyWhileWorking(true)])
            default: return .failure(Failure("For commands, say always (whenever they run) or working (only while they work)."))
            }
        case .network:
            guard let kbps = rate(values.joined()) else {
                return .failure(Failure("Give a speed, like 200 (KB/s), 500KB/s or 2MB/s."))
            }
            return .success([.threshold(.network, kbps)])
        case .cpu:
            let text = values.joined().replacingOccurrences(of: "%", with: "")
            guard let n = Int(text), (1...100).contains(n) else {
                return .failure(Failure("Give how busy, from 1 to 100 (percent of the whole processor)."))
            }
            return .success([.threshold(.cpu, n)])
        case .schedule:
            return schedule(values).map { [$0] }
        default:
            return .failure(Failure("\(kind.cliName) has nothing to set."))
        }
    }

    private static func wait(_ values: [String]) -> Result<TriggerChange, Failure> {
        // 5, 5m, 5min, 5 mins, 5 minutes
        let text = values.joined().lowercased()
        let digits = text.prefix { $0.isNumber }
        let unit = text.dropFirst(digits.count)
        guard ["", "m", "min", "mins", "minute", "minutes"].contains(String(unit)),
              let n = Int(digits), (0...120).contains(n) else {
            return .failure(Failure("Give a wait in minutes, from 0 to 120, like taurine trigger set wait 5"))
        }
        return .success(.wait(n))
    }

    /// "200" (KB/s), "200kb", "500KB/s", "2MB/s", "1.5mb"
    static func rate(_ text: String) -> Int? {
        var t = text.lowercased().replacingOccurrences(of: "/s", with: "").replacingOccurrences(of: " ", with: "")
        var scale = 1.0
        if t.hasSuffix("mb") { scale = 1000; t.removeLast(2) } else if t.hasSuffix("kb") { t.removeLast(2) }
        guard let n = Double(t), n > 0 else { return nil }
        let kbps = Int((n * scale).rounded())
        return (1...1_000_000).contains(kbps) ? kbps : nil
    }

    /// "weekdays 9-17", "mon-fri 09:00-17:30", "sat,sun all-day", "daily 22:00-06:00"
    static func schedule(_ values: [String]) -> Result<TriggerChange, Failure> {
        let usage = Failure("Give days and hours, like: weekdays 9-17, mon,wed,fri 08:30-12:00, or daily all-day")
        guard values.count == 2, let days = days(values[0]) else { return .failure(usage) }
        let hours = values[1].lowercased()
        if ["all-day", "allday", "all"].contains(hours) { return .success(.schedule(days: days, start: 0, end: 0)) }
        let parts = hours.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let from = ClockTime(parts[0]), let to = ClockTime(parts[1]) else { return .failure(usage) }
        let start = from.hour * 60 + from.minute, end = to.hour * 60 + to.minute
        // Same start and end means all day: only when that's asked for in words
        guard start != end else { return .failure(Failure("The start and end are the same. For all day, say: \(values[0]) all-day")) }
        return .success(.schedule(days: days, start: start, end: end))
    }

    /// Calendar weekdays, 1 Sunday to 7 Saturday
    static func days(_ text: String) -> Set<Int>? {
        let names = ["sun": 1, "mon": 2, "tue": 3, "wed": 4, "thu": 5, "fri": 6, "sat": 7]
        func day(_ s: Substring) -> Int? { names[String(s.prefix(3))] }
        switch text.lowercased() {
        case "weekdays": return [2, 3, 4, 5, 6]
        case "weekends", "weekend": return [1, 7]
        case "daily", "everyday", "every-day", "all": return Set(1...7)
        default: break
        }
        var result = Set<Int>()
        for piece in text.lowercased().split(separator: ",") {
            let ends = piece.split(separator: "-")
            if ends.count == 2, let a = day(ends[0]), let b = day(ends[1]) {
                // Monday-first order, so mon-sun and fri-mon both work
                var i = (a + 5) % 7
                let last = (b + 5) % 7
                while true {
                    result.insert(i == 6 ? 1 : i + 2)
                    if i == last { break }
                    i = (i + 1) % 7
                }
            } else if ends.count == 1, let d = day(ends[0]) {
                result.insert(d)
            } else {
                return nil
            }
        }
        return result.isEmpty ? nil : result
    }
}
