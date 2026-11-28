import SwiftUI

struct PanelView: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var selfUpdater: SelfUpdater
    @State private var showingSettings = false
    @State private var showingAbout = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    StatusCard()
                    LengthPicker()
                        .padding(.top, 6)
                    AutomaticSection()
                        .padding(.top, 6)
                    if prefs.showStats {
                        StatsCard()
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, PanelMetrics.inset)
                .padding(.bottom, 14)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity, alignment: .top)
            footer
        }
        .menuBarPanel()
    }

    // MARK: - Header

    private var header: some View {
        TimelineView(.periodic(from: .now, by: 20)) { timeline in
            headerContent(subtitle: HeaderText.text(controller: controller, now: timeline.date))
        }
    }

    private func headerContent(subtitle: String) -> some View {
        PanelHeader(title: "Taurine", subtitle: subtitle) {
            FizzingMascot(awake: controller.isAwake)
        } actions: {
            HeaderIconButton(symbol: "gearshape", help: "Settings") {
                showingSettings.toggle()
            }
            .popover(isPresented: $showingSettings, arrowEdge: .bottom) {
                SettingsView()
                    .environmentObject(controller)
                    .environmentObject(prefs)
                    .environmentObject(controller.closedLid)
                    .environmentObject(selfUpdater)
                    .environmentObject(ShortcutCenter.shared)
            }
            HeaderIconButton(symbol: "info", help: "About & help") {
                showingAbout.toggle()
            }
            .popover(isPresented: $showingAbout, arrowEdge: .bottom) {
                AboutPopover(app: .taurine) { Mascot(size: 56) }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        PanelFooter {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                Text(FooterText.text(controller: controller, now: timeline.date))
            }
        }
    }
}

/// The line under the app's name
enum HeaderText {
    @MainActor
    static func text(controller: AwakeController, now: Date = Date()) -> String {
        if controller.pausedForBattery && controller.timer == nil { return "Paused for the battery" }
        if let timer = controller.timer {
            if let left = timer.remaining(at: now) { return "Awake for \(Countdown.words(left)) more" }
            return "Awake until you stop it"
        }
        let reasons = controller.reasons
        if let first = reasons.first {
            return reasons.count == 1 ? first.text : "\(first.text) +\(reasons.count - 1)"
        }
        return "Your Mac sleeps as usual"
    }
}

enum FooterText {
    @MainActor
    static func text(controller: AwakeController, now: Date = Date()) -> String {
        guard let since = controller.awakeSince else {
            let triggers = controller.prefs.triggers
            let on = triggers.added.filter(triggers.isOn).count
            return on == 0 ? "Off" : "Watching \(on) trigger\(on == 1 ? "" : "s")"
        }
        return "Awake since \(since.formatted(date: .omitted, time: .shortened))"
    }
}

/// How a time left is written
enum Countdown {
    /// "1:23:05", "23:05", "0:05"
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "1 h 23 min", "23 min", "less than a minute"
    static func words(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.up))
        if seconds < 60 { return "less than a minute" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// For the menu bar: "1:23", "23m", "<1m"
    static func short(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return "<1m" }
        let minutes = Int((seconds / 60).rounded(.up))
        return minutes < 60 ? "\(minutes)m" : String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}
