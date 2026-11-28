import AppKit
import CoreLocation
import SwiftUI

/// The popover for changing one trigger
struct TriggerEditor: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    let kind: TriggerKind
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PopoverHeader(title: kind.title, subtitle: subtitle)
            content
            HStack {
                GhostButton(title: "Remove", symbol: "trash") {
                    close()
                    prefs.triggers.remove(kind)
                }
                Spacer()
                PillButton(title: "Done", symbol: "checkmark") { close() }
            }
            .padding(.top, 2)
        }
        .popoverChrome(width: 300)
    }

    private var subtitle: String {
        switch kind {
        case .command: "Stays awake while these commands are running"
        case .appOpen: "Stays awake while any of these apps is open"
        case .appFront: "Stays awake while you're using one of these apps"
        case .network: "Stays awake while data is going in or out"
        case .cpu: "Stays awake while the processor is working hard"
        case .power: "Stays awake whenever your Mac is on the charger"
        case .wifi: "Stays awake while you're on one of these networks"
        case .display: "Stays awake while a monitor is plugged in"
        case .schedule: "Stays awake during these hours"
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .command: CommandEditor()
        case .appOpen: AppListEditor(apps: $prefs.triggers.openApps)
        case .appFront: AppListEditor(apps: $prefs.triggers.frontApps)
        case .network: NetworkEditor()
        case .cpu: CPUEditor()
        case .power:
            InfoCard(text: controller.power.hasBattery
                     ? "Plug in, and your Mac stays awake until you unplug it."
                     : "This Mac has no battery, so it's always plugged in: this keeps it awake all the time.")
        case .wifi: WiFiEditor()
        case .display:
            InfoCard(text: MacHardware.hasLid
                     ? "Any screen other than the MacBook's own counts."
                     : "Desktop Macs always have a separate display, so this keeps it awake all the time.")
        case .schedule: ScheduleEditor()
        }
    }

    /// "120 KB/s", "1.2 MB/s"
    static func rate(_ bytesPerSecond: Double) -> String {
        TriggerSettings.rate(bytesPerSecond)
    }
}

private struct InfoCard: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.mono(10))
            .foregroundStyle(AppColors.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }
}

/// "Wait before stopping": a pause shorter than this doesn't end it
private struct GraceCard: View {
    @EnvironmentObject private var prefs: Preferences
    let what: String

    var body: some View {
        SettingCard(title: "Wait before stopping", detail: "So a short pause in \(what) doesn't let the Mac sleep", below: {
            PillPicker(selection: $prefs.triggers.graceMinutes, options: TriggerSettings.options(TriggerSettings.graceOptions, with: prefs.triggers.graceMinutes),
                       track: AppColors.ground) { "\($0) min" }
        })
    }
}

// MARK: - Commands

private struct CommandEditor: View {
    @EnvironmentObject private var prefs: Preferences
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Commands", detail: "Their names, as you'd type them in Terminal", below: {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(prefs.triggers.commands, id: \.self) { name in
                        HStack(spacing: 6) {
                            Image(systemName: "terminal")
                                .font(.system(size: 9))
                                .foregroundStyle(AppColors.secondaryText)
                            Text(name)
                                .font(.mono(10.5, weight: .semibold))
                                .foregroundStyle(AppColors.text)
                            if name.lowercased() == "claude" {
                                Text("Claude Code")
                                    .font(.mono(9))
                                    .foregroundStyle(AppColors.secondaryText)
                            }
                            Spacer()
                            Button {
                                prefs.triggers.commands.removeAll { $0 == name }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("Stop watching \(name)")
                        }
                    }
                    HStack(spacing: 6) {
                        TextField("e.g. make", text: $typed)
                            .textFieldStyle(.roundedBorder)
                            .font(.mono(10.5))
                            .onSubmit(add)
                        GhostButton(title: "Add") { add() }
                            .disabled(cleaned.isEmpty)
                    }
                    if !suggestions.isEmpty {
                        FlowLayout(spacing: 5) {
                            ForEach(suggestions, id: \.self) { name in
                                Button {
                                    prefs.triggers.commands.append(name)
                                } label: {
                                    Text("+ \(name)")
                                        .font(.mono(9.5, weight: .medium))
                                        .foregroundStyle(AppColors.text)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(AppColors.ground, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help(name == "claude" ? "Claude Code" : "Watch \(name)")
                            }
                        }
                    }
                }
            })
            SettingToggle(title: "Only while working",
                          detail: "Counts a command only while it, or something it started, is using the processor. An idle Claude Code session at its prompt doesn't count.",
                          isOn: $prefs.triggers.commandsOnlyWhenBusy)
            GraceCard(what: "the work")
        }
    }

    private var cleaned: String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/").last.map(String.init) ?? ""
    }

    private var suggestions: [String] {
        let have = Set(prefs.triggers.commands.map { $0.lowercased() })
        return TriggerSettings.commandSuggestions.filter { !have.contains($0.lowercased()) }
    }

    private func add() {
        let name = cleaned
        guard !name.isEmpty, !prefs.triggers.commands.contains(where: { $0.lowercased() == name.lowercased() }) else {
            typed = ""
            return
        }
        prefs.triggers.commands.append(name)
        typed = ""
    }
}

// MARK: - Apps

private struct AppListEditor: View {
    @Binding var apps: [WatchedApp]

    var body: some View {
        SettingCard(title: "Apps", detail: apps.isEmpty ? "Add the apps to watch" : "Any one of these will do", below: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(apps) { app in
                    HStack(spacing: 7) {
                        AppIcon(bundleID: app.bundleID)
                        Text(app.name)
                            .font(.mono(10.5, weight: .semibold))
                            .foregroundStyle(AppColors.text)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            apps.removeAll { $0 == app }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Stop watching \(app.name)")
                    }
                }
                HStack(spacing: 6) {
                    Menu {
                        let running = RunningApps.list.filter { app in !apps.contains { $0.bundleID == app.bundleID } }
                        if running.isEmpty { Text("No other apps are open") }
                        ForEach(running) { app in
                            Button(app.name) { apps.append(app) }
                        }
                    } label: {
                        Text("Add an open app")
                            .font(.mono(10.5, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    Spacer()
                    GhostButton(title: "Choose…") {
                        RunningApps.choose { picked in
                            for app in picked where !apps.contains(where: { $0.bundleID == app.bundleID }) {
                                apps.append(app)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        })
    }
}

private struct AppIcon: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed")
                .frame(width: 18, height: 18)
                .foregroundStyle(AppColors.secondaryText)
        }
    }
}

@MainActor
enum RunningApps {
    /// Open apps with a Dock icon, by name
    static var list: [WatchedApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in
                app.bundleIdentifier.map { WatchedApp(bundleID: $0, name: app.localizedName ?? $0) }
            }
            .reduce(into: [WatchedApp]()) { list, app in
                if !list.contains(where: { $0.bundleID == app.bundleID }) { list.append(app) }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func choose(_ picked: @escaping ([WatchedApp]) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Watch"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        picked(panel.urls.compactMap { url in
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            return WatchedApp(bundleID: id, name: name)
        })
    }
}

// MARK: - Network and processor

/// Reads the network and processor while an editor is open
@MainActor
private final class LiveReadout: ObservableObject {
    @Published var network: Double?
    @Published var cpu: Double?
    private let networkMeter = NetworkMeter()
    private let cpuMeter = CPUMeter()
    private var timer: Timer?

    func start() {
        read()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func read() {
        network = networkMeter.bytesPerSecond(now: Date()) ?? network
        cpu = cpuMeter.load() ?? cpu
    }
}

private struct NetworkEditor: View {
    @EnvironmentObject private var prefs: Preferences
    @StateObject private var live = LiveReadout()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Busy means over", detail: "In and out together, over Wi-Fi and Ethernet", below: {
                VStack(alignment: .leading, spacing: 8) {
                    PillPicker(selection: $prefs.triggers.networkKBps, options: TriggerSettings.options(TriggerSettings.networkOptions, with: prefs.triggers.networkKBps),
                               track: AppColors.ground) { TriggerEditor.rate(Double($0) * 1000) }
                    Text("Right now: \(live.network.map(TriggerEditor.rate) ?? "…")")
                        .font(.mono(9.5))
                        .foregroundStyle(AppColors.secondaryText)
                }
            })
            GraceCard(what: "the traffic")
        }
        .onAppear { live.start() }
        .onDisappear { live.stop() }
    }
}

private struct CPUEditor: View {
    @EnvironmentObject private var prefs: Preferences
    @StateObject private var live = LiveReadout()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Busy means over", detail: "Of the whole processor, all cores together", below: {
                VStack(alignment: .leading, spacing: 8) {
                    PillPicker(selection: $prefs.triggers.cpuPercent, options: TriggerSettings.options(TriggerSettings.cpuOptions, with: prefs.triggers.cpuPercent),
                               track: AppColors.ground) { "\($0)%" }
                    Text("Right now: \(live.cpu.map { "\(Int(($0 * 100).rounded()))%" } ?? "…")")
                        .font(.mono(9.5))
                        .foregroundStyle(AppColors.secondaryText)
                }
            })
            GraceCard(what: "the work")
        }
        .onAppear { live.start() }
        .onDisappear { live.stop() }
    }
}

// MARK: - Wi-Fi

private struct WiFiEditor: View {
    @EnvironmentObject private var prefs: Preferences
    @StateObject private var location = LocationPermission()
    @State private var current = WiFi.currentNetwork

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !WiFi.hasInterface {
                InfoCard(text: "This Mac has no Wi-Fi.")
            } else if !location.allowed {
                SettingCard(title: "Allow Location", detail: "macOS only tells apps the Wi-Fi network's name if they may use Location. Taurine doesn't look at where you are.", below: {
                    HStack {
                        PillButton(title: location.denied ? "Open Settings" : "Allow", symbol: "location.fill") {
                            if location.denied {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                            } else {
                                location.request()
                            }
                        }
                    }
                })
            }
            SettingCard(title: "Networks", detail: prefs.triggers.wifiNetworks.isEmpty ? "Add the networks to stay awake on" : "Any one of these will do", below: {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(prefs.triggers.wifiNetworks, id: \.self) { name in
                        HStack(spacing: 6) {
                            Image(systemName: "wifi")
                                .font(.system(size: 9))
                                .foregroundStyle(AppColors.secondaryText)
                            Text(name)
                                .font(.mono(10.5, weight: .semibold))
                                .foregroundStyle(AppColors.text)
                            if name == current {
                                TagPill(text: "Now", fill: AppColors.mint)
                            }
                            Spacer()
                            Button {
                                prefs.triggers.wifiNetworks.removeAll { $0 == name }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let current, !prefs.triggers.wifiNetworks.contains(current) {
                        GhostButton(title: "Add \(current)", symbol: "plus") {
                            prefs.triggers.wifiNetworks.append(current)
                        }
                    } else if current == nil && location.allowed {
                        Text("Not on Wi-Fi right now. Join a network to add it.")
                            .font(.mono(9.5))
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
            })
        }
        .onReceive(location.$allowed) { _ in current = WiFi.currentNetwork }
    }
}

/// Location permission, which macOS needs before it shares Wi-Fi names
@MainActor
final class LocationPermission: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var allowed = false
    @Published private(set) var denied = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        update(manager.authorizationStatus)
    }

    func request() {
        NSApp.activate(ignoringOtherApps: true)
        manager.requestWhenInUseAuthorization()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.update(status) }
    }

    private func update(_ status: CLAuthorizationStatus) {
        allowed = status == .authorizedAlways || status == .authorized
        denied = status == .denied || status == .restricted
    }
}

// MARK: - Schedule

private struct ScheduleEditor: View {
    @EnvironmentObject private var prefs: Preferences

    /// Monday first
    private let order = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingCard(title: "Days", detail: ScheduleText.summary(prefs.triggers), below: {
                HStack(spacing: 5) {
                    ForEach(order, id: \.self) { day in
                        let on = prefs.triggers.scheduleDays.contains(day)
                        Button {
                            if on { prefs.triggers.scheduleDays.remove(day) } else { prefs.triggers.scheduleDays.insert(day) }
                        } label: {
                            Text(ScheduleText.initials[day - 1])
                                .font(.mono(10.5, weight: .semibold))
                                .foregroundStyle(on ? AppColors.onSolid : AppColors.text)
                                .frame(width: 30, height: 30)
                                .background(on ? AppColors.solid : AppColors.ground, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .help(Calendar.current.weekdaySymbols[day - 1])
                    }
                }
            })
            SettingCard(title: "Hours", detail: "From the first time to the second. A later start than end runs overnight; the same time is all day.", below: {
                HStack(spacing: 8) {
                    timePicker($prefs.triggers.scheduleStart)
                    Text("to").font(.mono(10)).foregroundStyle(AppColors.secondaryText)
                    timePicker($prefs.triggers.scheduleEnd)
                    Spacer(minLength: 0)
                }
            })
        }
    }

    private func timePicker(_ minutes: Binding<Int>) -> some View {
        DatePicker("", selection: Binding {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }, displayedComponents: .hourAndMinute)
        .labelsHidden()
        .datePickerStyle(.field)
        .font(.mono(11))
        .fixedSize()
    }
}

// MARK: - Layout

/// Lays its children out in rows, wrapping when a row is full
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var items: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.items.isEmpty && row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
