import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

struct SettingsView: View {
    enum Tab: Hashable { case general, power, extras }

    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var selfUpdater: SelfUpdater
    @State private var tab: Tab

    init(tab: Tab = .general) {
        _tab = State(initialValue: tab)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PopoverHeader(title: "Settings", subtitle: "Taurine preferences")
                .padding(.bottom, 2)
            PillPicker(selection: $tab, options: [.general, .power, .extras], track: AppColors.surface) {
                switch $0 {
                case .general: "General"
                case .power: "Power"
                case .extras: "Extras"
                }
            }
            .padding(.bottom, 4)
            CappedScroll {
                switch tab {
                case .general: GeneralSettings()
                case .power: PowerSettings()
                case .extras: ExtrasSettings()
                }
            }
        }
        .popoverChrome(width: 310)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var selfUpdater: SelfUpdater
    @EnvironmentObject private var shortcuts: ShortcutCenter
    @State private var launchAtLogin = (SMAppService.mainApp.status == .enabled)
    @State private var loginItemError: String?
    @State private var notificationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Default length", detail: "For Keep awake, right-click, the shortcut and taurine on", trailing: {
                Picker("Length", selection: $prefs.defaultLength) {
                    ForEach(Preferences.lengths, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .font(.mono(10))
                .fixedSize()
            })

            SettingToggle(title: "Keep the screen on", detail: "While a timer runs. Off: the screen can turn off, but your Mac keeps working.",
                          isOn: $prefs.keepScreenOn)
            SettingToggle(title: "Screen on for automatic too", detail: "Triggers and taurine while keep the screen on as well",
                          isOn: $prefs.automaticKeepsScreenOn)

            SettingCard(title: "Keyboard shortcut", detail: "Turns Taurine on or off from any app", trailing: {
                ShortcutRecorder(combo: $prefs.hotKey)
            }, below: {
                if shortcuts.failed, prefs.hotKey != nil {
                    SettingNote("Another app already uses that shortcut. Try a different one.")
                }
            })

            SettingToggle(title: "Time left in the menu bar", detail: "Next to the can, while a timer runs",
                          isOn: $prefs.showTimeInMenuBar)
            SettingToggle(title: "Tell me when time's up", detail: "A notification, with buttons for more time",
                          isOn: Binding(get: { prefs.notifyWhenDone }, set: { setNotify($0) })) {
                if let notificationError { SettingNote(notificationError) }
            }
            SettingToggle(title: "Start when Taurine opens", detail: "Keeps your Mac awake straight away, for the default length",
                          isOn: $prefs.startOnLaunch)
            SettingToggle(title: "Weekly stats", detail: "How long your Mac was kept awake, in the panel",
                          isOn: $prefs.showStats)

            SettingToggle(title: "Launch at login", detail: "Start Taurine when you log in",
                          isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) })) {
                if let loginItemError { SettingNote(loginItemError) }
            }

            UpdateBlock(updater: selfUpdater, app: .taurine)
        }
    }

    private func setNotify(_ on: Bool) {
        notificationError = nil
        guard on else { prefs.notifyWhenDone = false; return }
        prefs.notifyWhenDone = true
        Notifier.requestPermission { granted in
            DispatchQueue.main.async {
                if !granted { notificationError = "Allow Taurine in System Settings → Notifications." }
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginItemError = "Couldn't change the login item: \(error.localizedDescription)"
        }
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        if enabled && status == .requiresApproval {
            loginItemError = "Allow Taurine in System Settings → General → Login Items."
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

// MARK: - Power

private struct PowerSettings: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var closedLid: ClosedLid
    @State private var accessibilityAllowed = Jiggler.hasPermission
    /// A hidden setting shows the MacBook settings on a desktop, for trying them out:
    /// defaults write com.rossnicholson.Taurine pretendLaptop -bool YES
    private var laptop: Bool {
        if UserDefaults.standard.bool(forKey: "pretendLaptop") { return true }
        return MacHardware.hasLid || controller.power.hasBattery
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !laptop {
                SettingNote("This Mac has no battery or lid, so the battery and closed-lid settings only matter on a MacBook.",
                            isError: false)
                    .padding(.horizontal, 2)
            }
            Group {
                SettingToggle(title: "Stop when the battery is low",
                              detail: "Ends the timer and pauses triggers until you plug in",
                              isOn: $prefs.lowBatteryStop) {
                    if prefs.lowBatteryStop {
                        HStack(spacing: 8) {
                            Slider(value: Binding(get: { Double(prefs.lowBatteryLevel) },
                                                  set: { prefs.lowBatteryLevel = Int($0) }),
                                   in: 5...50, step: 5)
                                .controlSize(.small)
                                .tint(AppColors.toggle)
                            Text("\(prefs.lowBatteryLevel)%")
                                .font(.mono(10.5, weight: .semibold))
                                .foregroundStyle(AppColors.text)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }
                SettingToggle(title: "Stop when unplugged", detail: "Ends the timer when you take the charger out",
                              isOn: $prefs.stopWhenUnplugged)
                closedLidCard
            }
            .disabled(!laptop)
            .opacity(laptop ? 1 : 0.55)

            SettingToggle(title: "Look active in chat apps",
                          detail: "Teams, Slack and the like mark you away when you've not touched the Mac for a while. While Taurine keeps it awake, it nudges the pointer (without moving it) after a minute idle. That also keeps the screen on.",
                          isOn: Binding(get: { prefs.lookActive }, set: { setLookActive($0) })) {
                if prefs.lookActive && !accessibilityAllowed {
                    VStack(alignment: .leading, spacing: 6) {
                        SettingNote("Taurine needs Accessibility to do this: turn it on in System Settings → Privacy & Security → Accessibility.")
                        GhostButton(title: "Open Accessibility") { Jiggler.openPrivacySettings() }
                    }
                }
            }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
                accessibilityAllowed = Jiggler.hasPermission
            }
        }
    }

    private var closedLidCard: some View {
        SettingToggle(title: "Keep running with the lid closed",
                      detail: "Shut the lid and your MacBook carries on, without the charger and screen Apple usually needs. Only while Taurine keeps it awake.",
                      isOn: Binding(get: { prefs.closedLid }, set: { setClosedLid($0) })) {
            if prefs.closedLid {
                VStack(alignment: .leading, spacing: 8) {
                    switch closedLid.status {
                    case .ready:
                        HStack(spacing: 6) {
                            Circle().fill(closedLid.isActive ? AppColors.toggle : AppColors.secondaryText.opacity(0.5))
                                .frame(width: 7, height: 7)
                            Text(closedLid.isActive ? "On now: closing the lid won't sleep" : "Ready")
                                .font(.mono(9.5, weight: .semibold))
                                .foregroundStyle(AppColors.text)
                        }
                    case .needsApproval:
                        SettingNote("Allow Taurine in System Settings → General → Login Items (under Allow in the Background).")
                        HStack {
                            GhostButton(title: "Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                            GhostButton(title: "Check") { closedLid.refreshStatus() }
                        }
                    case .notInstalled, .failed:
                        SettingNote("This needs a small helper that's allowed to change macOS's sleep setting. You'll be asked to allow it.",
                                    isError: false)
                        PillButton(title: "Set up", symbol: "lock.open.fill") { closedLid.install() }
                    }
                    if let error = closedLid.lastError { SettingNote(error) }
                    Toggle(isOn: $prefs.closedLidOnlyOnPower) {
                        Text("Only while plugged in")
                            .font(.mono(10, weight: .semibold))
                            .foregroundStyle(AppColors.text)
                    }
                    .toggleStyle(.houseSwitch)
                    .controlSize(.mini)
                    SettingNote("A MacBook running shut in a bag can get hot. Taurine switches this off when it stops, quits or the battery gets low.",
                                isError: false)
                }
            }
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            if prefs.closedLid && closedLid.status != .ready { closedLid.refreshStatus() }
        }
    }

    private func setClosedLid(_ on: Bool) {
        prefs.closedLid = on
        if on && closedLid.status == .notInstalled { closedLid.install() }
    }

    private func setLookActive(_ on: Bool) {
        prefs.lookActive = on
        if on && !Jiggler.hasPermission {
            Jiggler.requestPermission()
            accessibilityAllowed = Jiggler.hasPermission
        }
    }
}

// MARK: - Extras

private struct ExtrasSettings: View {
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Command line", detail: "taurine 2h · taurine off · taurine while make · taurine trigger add command claude", below: {
                VStack(alignment: .leading, spacing: 8) {
                    if let installed = CommandLineTool.installedPath {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColors.toggle)
                            Text("Installed at \(installed)")
                                .font(.mono(9.5))
                                .foregroundStyle(AppColors.text)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    } else {
                        Text("To use it in Terminal, run this once (it asks for your password):")
                            .font(.mono(9.5))
                            .foregroundStyle(AppColors.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        codeLine(CommandLineTool.installCommand)
                    }
                    GhostButton(title: "Help", symbol: "questionmark") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/RossNicholson/taurine#command-line")!)
                    }
                }
            })

            SettingCard(title: "Shortcuts", detail: "Keep Mac Awake, Stop Keeping Awake, Toggle and Is Mac Kept Awake? are in the Shortcuts app", trailing: {
                GhostButton(title: "Open") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                }
            })

            SettingCard(title: "Links", detail: "Other apps and scripts can open these", below: {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(["taurine://on?for=1h", "taurine://until?time=18:00", "taurine://forever", "taurine://off",
                             "taurine://toggle"], id: \.self) { link in
                        codeLine(link)
                    }
                }
            })
        }
    }

    private func codeLine(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.mono(9.5))
                .foregroundStyle(AppColors.text)
                .lineLimit(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = text
            } label: {
                Image(systemName: copied == text ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(AppColors.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Copy")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(AppColors.ground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

enum CommandLineTool {
    /// Screenshots show the installed location rather than a build folder
    nonisolated(unsafe) static var appURLForScreenshots: URL?

    /// The tool inside the app
    static var bundledPath: String {
        (appURLForScreenshots ?? Bundle.main.bundleURL).appendingPathComponent("Contents/Helpers/taurine").path
    }

    /// Where `taurine` is installed, if it is (Homebrew's cask links it)
    static var installedPath: String? {
        ["/opt/homebrew/bin/taurine", "/usr/local/bin/taurine"].first { FileManager.default.fileExists(atPath: $0) }
    }

    static var installCommand: String {
        "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(bundledPath)' /usr/local/bin/taurine"
    }
}

/// Its content at full height, scrolling only when that wouldn't fit on the screen
struct CappedScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 300

    private var cap: CGFloat {
        max(360, (NSScreen.main?.visibleFrame.height ?? 800) - 200)
    }

    var body: some View {
        ScrollView {
            content
                .background(GeometryReader { geo in
                    Color.clear.preference(key: ContentHeightKey.self, value: geo.size.height)
                })
        }
        .scrollIndicators(.automatic)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, cap))
        .onPreferenceChange(ContentHeightKey.self) { height = $0 }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
