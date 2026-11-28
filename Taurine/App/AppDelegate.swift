import AppKit
import Combine
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var panel: MenuBarPanelController!
    private var cancellables = Set<AnyCancellable>()
    private var iconTimer: Timer?
    private var lastIcon: (step: Int, title: String)?
    private var launched = false
    /// Links that arrived before launch finished
    private var pending: [Command] = []

    let prefs = Preferences.shared
    let controller = AwakeController.shared
    let selfUpdater = SelfUpdater(app: .taurine)

    static let panelDefaultSize = NSSize(width: 320, height: 640)
    static let panelMinimumSize = NSSize(width: PanelMetrics.width, height: 420)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.imagePosition = .imageLeading
        panel = MenuBarPanelController(statusItem: statusItem)
        panel.onOpen = { [weak self] in self?.controller.tick() }
        panel.setContent(defaultSize: Self.panelDefaultSize, minimumSize: Self.panelMinimumSize) {
            PanelView()
                .environmentObject(controller)
                .environmentObject(prefs)
                .environmentObject(selfUpdater)
        }
        // Left click opens the panel; right click (or Control-click) turns it on or off
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)

        controller.objectWillChange.merge(with: prefs.objectWillChange)
            .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
            .store(in: &cancellables)
        // The drink goes down as the timer runs
        iconTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
        updateStatusItem()

        // Leave the Mac alone when launched as a unit-test host
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        #if DEBUG
        // `-demo YES` shows a running timer and triggers without touching power settings
        if UserDefaults.standard.bool(forKey: "demo") {
            Demo.show(on: controller, prefs: prefs)
            launched = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.panel.open() }
            return
        }
        #endif

        Notifier.setUp(delegate: self)
        controller.onTimerEnded = { [weak self] stillAwake in
            guard self?.prefs.notifyWhenDone == true else { return }
            Notifier.timerEnded(stillAwake: stillAwake)
        }
        controller.onAutoStop = { Notifier.autoStop($0) }
        // Ask about notifications the first time a timer with an end starts
        controller.$timer
            .compactMap { $0?.ends }
            .first()
            .sink { [weak self] _ in if self?.prefs.notifyWhenDone == true { Notifier.requestPermission() } }
            .store(in: &cancellables)

        ShortcutCenter.shared.start(prefs: prefs) { [weak self] in self?.controller.toggle() }
        controller.run()
        if prefs.startOnLaunch { controller.start() }
        launched = true
        pending.forEach { controller.perform($0) }
        pending = []

        Task { await selfUpdater.checkSilent() }

        // First run: show the panel so people see where Taurine lives
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.panel.open() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutDown()
    }

    // MARK: - Links

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = Command(url: url) else { continue }
            if launched { controller.perform(command) } else { pending.append(command) }
        }
    }

    // MARK: - Menu bar

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        let quickToggle = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if quickToggle {
            panel.close()
            controller.toggle()
        } else {
            panel.toggle()
        }
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let now = Date()
        let level: Double? = controller.isAwake ? (controller.timer?.fractionLeft(at: now) ?? 1) : nil
        var title = ""
        if prefs.showTimeInMenuBar, let left = controller.timer?.remaining(at: now) {
            title = " " + Countdown.short(left)
        }
        let step = MenuBarIcon.step(level)
        if lastIcon?.step != step || lastIcon?.title != title {
            lastIcon = (step, title)
            button.image = MenuBarIcon.image(level: level)
            button.title = title
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .medium)
        }
        button.toolTip = "Taurine: " + HeaderText.text(controller: controller, now: now)
            + "\nClick for the panel, right-click to turn on or off"
    }

    // MARK: - Notifications

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch action {
                case Notifier.add30: self.controller.extend(by: 30 * 60)
                case Notifier.add60: self.controller.extend(by: 3600)
                default: self.panel.open()
                }
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
