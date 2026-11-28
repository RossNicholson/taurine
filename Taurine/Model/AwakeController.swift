import AppKit
import IOKit.pwr_mgt
import Combine

/// A timer you started: for a while, until a time, or until you stop it
struct AwakeTimer: Equatable, Sendable {
    var started: Date
    /// nil: until you stop it
    var ends: Date?

    func remaining(at now: Date) -> TimeInterval? {
        ends.map { max(0, $0.timeIntervalSince(now)) }
    }

    /// 1 when it starts, 0 when it ends; 1 for a timer with no end
    func fractionLeft(at now: Date) -> Double {
        guard let ends else { return 1 }
        let total = ends.timeIntervalSince(started)
        guard total > 0 else { return 0 }
        return min(1, max(0, ends.timeIntervalSince(now) / total))
    }
}

/// A process that keeps the Mac awake until it ends (`taurine while`, `taurine wait`)
struct Hold: Equatable, Identifiable, Sendable {
    var pid: Int32
    var label: String
    var since: Date
    var id: Int32 { pid }
}

/// Decides whether the Mac stays awake, from your timer, held processes and
/// triggers, and makes it so: power assertions, closed-lid mode, "look
/// active", the status file and the stats.
@MainActor
final class AwakeController: ObservableObject {
    static let shared = AwakeController(prefs: .shared)

    let prefs: Preferences
    let closedLid: ClosedLid

    @Published private(set) var timer: AwakeTimer?
    @Published private(set) var holds: [Hold] = []
    @Published private(set) var triggerReasons: [Reason] = []
    @Published private(set) var power: PowerSource
    /// The battery went below the level in Settings: holds and triggers wait
    /// until it's charged or plugged in
    @Published private(set) var pausedForBattery = false
    /// When the Mac started being kept awake (any reason)
    @Published private(set) var awakeSince: Date?

    /// The timer ran out. Passes what's still keeping the Mac awake, if anything.
    var onTimerEnded: (([Reason]) -> Void)?
    /// Taurine stopped by itself: low battery or unplugged
    var onAutoStop: ((String) -> Void)?

    private let assertion = PowerAssertion()
    private let jiggler = Jiggler()
    private let probe = SystemProbe()
    private var evaluator = TriggerEvaluator()
    private var tickTimer: Timer?
    private var endTimer: Timer?
    private var holdSources: [Int32: DispatchSourceProcess] = [:]
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var lastStatus: StatusFile?
    private var statsMark: Date?
    private var unsavedStats: [String: Double] = [:]
    private var lastStatsSave = Date()
    private var running = false

    init(prefs: Preferences, power: PowerSource = PowerSource.read(), closedLid: ClosedLid? = nil) {
        self.prefs = prefs
        self.power = power
        self.closedLid = closedLid ?? ClosedLid()
    }

    // MARK: - Running

    /// Starts watching triggers and power. Not called in tests or screenshots.
    func run() {
        guard !running else { return }
        running = true
        tickTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tickTimer?.tolerance = 1
        // Apps opening, closing and coming to the front are worth a look straight away
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        })
        // Settings that change what's held: apply them now, not at the next tick
        prefs.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.tick() }
            .store(in: &cancellables)
        tick()
    }

    /// Lets go of everything, e.g. when quitting
    func shutDown() {
        tickTimer?.invalidate()
        endTimer?.invalidate()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        observers = []
        holdSources.values.forEach { $0.cancel() }
        holdSources = [:]
        recordStats(now: Date(), awake: isAwake)
        saveStats(force: true)
        assertion.release()
        jiggler.setRunning(false)
        closedLid.set(false)
        writeStatus(StatusFile(awake: false, until: nil, forever: false, reasons: [], pausedForBattery: false, updated: Date()))
    }

    // MARK: - State

    /// Everything keeping the Mac awake right now, timer first
    var reasons: [Reason] {
        var list: [Reason] = []
        if let timer {
            list.append(Reason(source: .timer, text: timer.ends == nil ? "Until you stop it" : "Timer"))
        }
        if !pausedForBattery {
            list += holds.map { Reason(source: .command(pid: $0.pid), text: "\($0.label) is running") }
            list += triggerReasons
        }
        return list
    }

    var isAwake: Bool { !reasons.isEmpty }
    /// Something other than your timer is keeping it awake
    var isAutomatic: Bool { reasons.contains { $0.source != .timer } }

    // MARK: - Timer

    /// Stays awake for `length`, or the default length from Settings
    func start(_ length: Length? = nil, now: Date = Date()) {
        let length = length ?? prefs.defaultLength
        timer = AwakeTimer(started: now, ends: length.seconds.map { now.addingTimeInterval(TimeInterval($0)) })
        timerChanged(now: now)
    }

    func start(until date: Date, now: Date = Date()) {
        guard date > now else { return }
        timer = AwakeTimer(started: now, ends: date)
        timerChanged(now: now)
    }

    /// Adds time to the timer, or starts one for that long
    func extend(by seconds: TimeInterval, now: Date = Date()) {
        if var current = timer, let ends = current.ends {
            current.ends = max(ends, now).addingTimeInterval(seconds)
            // Draining starts again from full
            current.started = now
            timer = current
            timerChanged(now: now)
        } else if timer == nil {
            start(.seconds(Int(seconds)), now: now)
        }
    }

    /// Stops your timer and anything held from the command line. Triggers
    /// carry on: they're switched off in the panel.
    func stop(now: Date = Date()) {
        timer = nil
        for hold in holds { holdSources[hold.pid]?.cancel() }
        holdSources = [:]
        holds = []
        timerChanged(now: now)
    }

    func toggle(now: Date = Date()) {
        if timer != nil || !holds.isEmpty { stop(now: now) } else { start(now: now) }
    }

    func perform(_ command: Command, now: Date = Date()) {
        // The command line tool waits for a fresh status, even if nothing changed
        lastStatus = nil
        defer { if lastStatus == nil { apply(now: now) } }
        switch command {
        case .on(let length): start(length, now: now)
        case .until(let hour, let minute):
            start(until: ClockTime(hour: hour, minute: minute).next(after: now), now: now)
        case .off: stop(now: now)
        case .toggle: toggle(now: now)
        case .hold(let pid, let label): hold(pid: pid, label: label, now: now)
        case .release(let pid): release(pid: pid, now: now)
        case .trigger(let request):
            triggerAnswer = (request.reply, changeTriggers(request))
            // Look again straight away, so `taurine triggers` shows the effect
            if running { tick(now: now) }
        }
    }

    /// Closed-lid mode was wanted at the last apply
    private var closedLidWanted = false

    /// When closed-lid mode ends with the lid already shut (in a bag, say),
    /// macOS doesn't look at the lid again, so the Mac would keep running.
    /// Put it to sleep, as shutting the lid would have. Not with a screen
    /// plugged in: that's Apple's own clamshell mode.
    private func sleepIfLidShut() {
        guard MacHardware.hasLid else { return }
        // Give the helper a moment to switch "never sleep" off first
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard MacHardware.lidClosed, NSScreen.screens.isEmpty else { return }
            let port = IOPMFindPowerManagement(kIOMainPortDefault)
            guard port != 0 else { return }
            IOPMSleepSystem(port)
            IOServiceClose(port)
        }
    }

    /// The last trigger request answered, and why it was refused (nil when it wasn't)
    private var triggerAnswer: (reply: String, refused: String?)?

    /// Makes all of a request's changes, or none; says why not
    private func changeTriggers(_ request: TriggerRequest) -> String? {
        guard request.key == CLIKey.readOrMake() else {
            return "Taurine only takes trigger changes from its own taurine command"
        }
        var settings = prefs.triggers
        for change in request.changes {
            if let problem = settings.problem(with: change) { return problem }
            settings.apply(change)
        }
        prefs.triggers = settings
        return nil
    }

    private func timerChanged(now: Date) {
        endTimer?.invalidate()
        endTimer = nil
        if let ends = timer?.ends {
            let fire = Timer(fire: ends, interval: 0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkTimer(now: Date()) }
            }
            RunLoop.main.add(fire, forMode: .common)
            endTimer = fire
        }
        apply(now: now)
    }

    /// Ends the timer if its time is up
    func checkTimer(now: Date) {
        guard let ends = timer?.ends, ends <= now.addingTimeInterval(0.5) else { return }
        timer = nil
        endTimer?.invalidate()
        endTimer = nil
        apply(now: now)
        onTimerEnded?(reasons)
    }

    // MARK: - Holds

    func hold(pid: Int32, label: String, now: Date = Date()) {
        guard pid > 0, !holds.contains(where: { $0.pid == pid }) else { return }
        // Already gone (it finished before we heard): nothing to hold
        guard kill(pid, 0) == 0 || errno == EPERM else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.release(pid: pid, now: Date()) }
        }
        source.resume()
        holdSources[pid] = source
        holds.append(Hold(pid: pid, label: label, since: now))
        apply(now: now)
    }

    func release(pid: Int32, now: Date = Date()) {
        holdSources.removeValue(forKey: pid)?.cancel()
        guard holds.contains(where: { $0.pid == pid }) else { return }
        holds.removeAll { $0.pid == pid }
        apply(now: now)
    }

    // MARK: - Every few seconds

    func tick(now: Date = Date()) {
        updatePower(PowerSource.read(), now: now)
        let settings = prefs.triggers
        if settings.hasAnyOn {
            let snapshot = probe.snapshot(for: settings, power: power, now: now)
            triggerReasons = evaluator.evaluate(settings, snapshot)
        } else if !triggerReasons.isEmpty {
            triggerReasons = []
        }
        checkTimer(now: now)
        apply(now: now)
    }

    /// Battery rules: stop when it gets low, or when unplugged
    func updatePower(_ new: PowerSource, now: Date = Date()) {
        let old = power
        if new != old { power = new }
        let low = prefs.lowBatteryStop && new.hasBattery && !new.onAC && (new.percent ?? 100) <= prefs.lowBatteryLevel
        if low && !pausedForBattery {
            pausedForBattery = true
            // Crossing the line ends the timer; starting one again after that is your call
            if timer != nil || !holds.isEmpty || !triggerReasons.isEmpty {
                // Holds and triggers pick up again on the charger; the timer is over
                let resumes = !holds.isEmpty || !triggerReasons.isEmpty
                let hadTimer = timer != nil
                timer = nil
                timerChanged(now: now)
                var text = "The battery is at \(new.percent ?? 0)%, so Taurine let your Mac sleep."
                if resumes { text += " Triggers and commands carry on when you plug in." }
                if hadTimer { text += " The timer has ended." }
                onAutoStop?(text)
            }
        } else if !low && pausedForBattery {
            pausedForBattery = false
        }
        if prefs.stopWhenUnplugged, old.onAC, !new.onAC, new.hasBattery, timer != nil {
            timer = nil
            timerChanged(now: now)
            onAutoStop?("Your Mac was unplugged, so Taurine stopped its timer.")
        }
    }

    // MARK: - Making it so

    private func apply(now: Date) {
        let reasons = self.reasons
        let awake = !reasons.isEmpty
        recordStats(now: now, awake: awake)
        if awake, awakeSince == nil { awakeSince = now } else if !awake, awakeSince != nil { awakeSince = nil }

        let timerWantsScreen = timer != nil && prefs.keepScreenOn
        let automaticWantsScreen = reasons.contains { $0.source != .timer } && prefs.automaticKeepsScreenOn
        let name = "Taurine: " + (reasons.first?.text ?? "")
        assertion.update(system: awake, display: awake && (timerWantsScreen || automaticWantsScreen), name: name)

        let lidAllowed = !prefs.closedLidOnlyOnPower || power.onAC || !power.hasBattery
        let lidWanted = awake && prefs.closedLid && lidAllowed
        if closedLidWanted && !lidWanted && closedLid.isActive { sleepIfLidShut() }
        closedLidWanted = lidWanted
        closedLid.set(lidWanted)

        jiggler.setRunning(awake && prefs.lookActive)

        var status = StatusFile(awake: awake, until: timer?.ends, forever: timer != nil && timer?.ends == nil,
                                reasons: reasons.map(\.text), pausedForBattery: pausedForBattery, updated: now)
        status.triggers = prefs.triggers
        var active = [String: String]()
        for reason in triggerReasons {
            if case .trigger(let kind) = reason.source {
                active[kind.cliName] = reason.windingDown ? "\(reason.text), finishing up" : reason.text
            }
        }
        status.triggersNow = active
        status.answered = triggerAnswer?.reply
        status.refused = triggerAnswer?.refused
        writeStatus(status)
    }

    /// Whether the assertions are held, for tests
    var holdsAssertion: (system: Bool, display: Bool) { (assertion.holdsSystem, assertion.holdsDisplay) }

    #if DEBUG
    /// Sets what the panel shows, for the demo and screenshots. Holds no assertions.
    func setDemoState(timer: AwakeTimer?, holds: [Hold], triggers: [Reason], power: PowerSource, pausedForBattery: Bool) {
        self.timer = timer
        self.holds = holds
        self.triggerReasons = triggers
        self.power = power
        self.pausedForBattery = pausedForBattery
        awakeSince = isAwake ? (timer?.started ?? Date()) : nil
    }

    /// Sets the trigger reasons directly, for tests
    func setTriggerReasonsForTesting(_ reasons: [Reason]) {
        triggerReasons = reasons
        apply(now: Date())
    }
    #endif

    private func writeStatus(_ status: StatusFile) {
        guard running else { return }
        var compare = status
        compare.updated = lastStatus?.updated ?? status.updated
        compare.writeID = lastStatus?.writeID
        // Rewrite when something changed, and now and then so the tool can tell it's fresh
        if compare == lastStatus, let last = lastStatus, status.updated.timeIntervalSince(last.updated) < 60 { return }
        var fresh = status
        fresh.writeID = UUID().uuidString
        lastStatus = fresh
        try? fresh.write()
    }

    // MARK: - Stats

    private func recordStats(now: Date, awake: Bool) {
        defer { statsMark = awake ? now : nil }
        guard let mark = statsMark, now > mark else { return }
        // A long gap means the Mac slept (lid shut, battery out): don't count it
        let seconds = now.timeIntervalSince(mark)
        guard seconds < 120 else { return }
        unsavedStats[Stats.day(of: now), default: 0] += seconds
        saveStats(force: false)
    }

    private func saveStats(force: Bool) {
        guard !unsavedStats.isEmpty, force || Date().timeIntervalSince(lastStatsSave) > 60 else { return }
        var all = prefs.awakeSeconds
        for (day, seconds) in unsavedStats { all[day, default: 0] += seconds }
        prefs.awakeSeconds = Stats.pruned(all, now: Date())
        unsavedStats = [:]
        lastStatsSave = Date()
    }

    /// Seconds awake per day, including what hasn't been saved yet
    var awakeSeconds: [String: Double] {
        var all = prefs.awakeSeconds
        for (day, seconds) in unsavedStats { all[day, default: 0] += seconds }
        return all
    }
}

enum Stats {
    static func day(of date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The last `count` days, oldest first, with their seconds
    static func lastDays(_ count: Int, from seconds: [String: Double], now: Date = Date(),
                         calendar: Calendar = .current) -> [(date: Date, seconds: Double)] {
        (0..<count).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: now) else { return nil }
            return (date, seconds[day(of: date, calendar: calendar)] ?? 0)
        }
    }

    /// Keeps two months
    static func pruned(_ seconds: [String: Double], now: Date, calendar: Calendar = .current) -> [String: Double] {
        guard let cutoff = calendar.date(byAdding: .day, value: -62, to: now) else { return seconds }
        let oldest = day(of: cutoff, calendar: calendar)
        return seconds.filter { $0.key >= oldest }
    }

    /// "14 h 20 min", "45 min", "0 min"
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
