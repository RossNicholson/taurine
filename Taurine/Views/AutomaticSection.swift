import AppKit
import SwiftUI

/// "Automatic": the triggers you've added, anything held from the command
/// line, and a menu to add another trigger
struct AutomaticSection: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    @State private var editing: TriggerKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Automatic")
            if prefs.triggers.added.isEmpty && controller.holds.isEmpty {
                Text("Keep your Mac awake by itself, e.g. while Claude Code is working, a download runs or Xcode is open.")
                    .font(.mono(9.5))
                    .foregroundStyle(AppColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 2)
            }
            ForEach(controller.holds) { hold in
                HoldRow(hold: hold)
            }
            ForEach(prefs.triggers.added) { kind in
                TriggerRow(kind: kind, active: activeReason(kind), editing: $editing)
            }
            if prefs.triggers.added.count < TriggerKind.allCases.count {
                addMenu
                    .padding(.top, 2)
            }
        }
    }

    private func activeReason(_ kind: TriggerKind) -> Reason? {
        guard !controller.pausedForBattery else { return nil }
        return controller.triggerReasons.first { $0.source == .trigger(kind) }
    }

    private var addMenu: some View {
        Menu {
            ForEach(TriggerKind.allCases.filter { !prefs.triggers.added.contains($0) }) { kind in
                Button {
                    prefs.triggers.add(kind)
                    // Ones that need choices open straight away
                    if [.command, .appOpen, .appFront, .wifi, .schedule].contains(kind) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { editing = kind }
                    }
                } label: {
                    Label {
                        Text(kind.title)
                        Text(kind.blurb)
                    } icon: {
                        Image(systemName: kind.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold))
                Text("Add a trigger").font(.mono(11, weight: .medium))
            }
            .foregroundStyle(AppColors.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppColors.surface, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(AppColors.hairline))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// One trigger: its switch, what it watches, and whether it's holding the Mac awake now
private struct TriggerRow: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences
    let kind: TriggerKind
    let active: Reason?
    @Binding var editing: TriggerKind?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            SymbolTile(symbol: kind.symbol, fill: active != nil ? AppColors.mint : tileColour, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.mono(10.5, weight: .semibold))
                    .foregroundStyle(AppColors.text)
                    .lineLimit(1)
                Text(summary)
                    .font(.mono(9))
                    .foregroundStyle(active != nil ? AppColors.text : AppColors.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(get: { prefs.triggers.isOn(kind) },
                                     set: { prefs.triggers.setOn(kind, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(AppColors.toggle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .card(hovered: hovering)
        .contentShape(RoundedRectangle(cornerRadius: Radius.row))
        .onHover { hovering = $0 }
        .onTapGesture { editing = kind }
        .help("Click to change this trigger")
        .contextMenu {
            Button("Change…") { editing = kind }
            Button(prefs.triggers.isOn(kind) ? "Switch Off" : "Switch On") {
                prefs.triggers.setOn(kind, !prefs.triggers.isOn(kind))
            }
            Divider()
            Button("Remove") { prefs.triggers.remove(kind) }
        }
        .popover(isPresented: Binding(get: { editing == kind }, set: { if !$0 { editing = nil } }),
                 arrowEdge: .leading) {
            TriggerEditor(kind: kind) { editing = nil }
                .environmentObject(controller)
                .environmentObject(prefs)
        }
    }

    private var tileColour: Color {
        prefs.triggers.isOn(kind) ? AppColors.butter : AppColors.ground
    }

    /// What it's watching, or what it's doing now
    private var summary: String {
        if let active { return active.windingDown ? "\(active.text), finishing up" : "Now: \(active.text)" }
        let t = prefs.triggers
        if !t.isOn(kind) { return "Switched off" }
        switch kind {
        case .command: return t.commands.isEmpty ? "Choose commands" : t.commands.joined(separator: ", ")
        case .appOpen: return t.openApps.isEmpty ? "Choose apps" : t.openApps.map(\.name).joined(separator: ", ")
        case .appFront: return t.frontApps.isEmpty ? "Choose apps" : t.frontApps.map(\.name).joined(separator: ", ")
        case .network: return "Over \(TriggerEditor.rate(Double(t.networkKBps) * 1000))"
        case .cpu: return "Over \(t.cpuPercent)% busy"
        case .power: return controller.power.hasBattery ? "On the charger" : "Always: this Mac has no battery"
        case .wifi: return t.wifiNetworks.isEmpty ? "Choose networks" : t.wifiNetworks.joined(separator: ", ")
        case .display: return "Any screen but the built-in one"
        case .schedule: return ScheduleText.summary(t)
        }
    }
}

/// A process held from the command line (`taurine while`, `taurine wait`)
private struct HoldRow: View {
    @EnvironmentObject private var controller: AwakeController
    let hold: Hold

    var body: some View {
        HStack(spacing: 10) {
            SymbolTile(symbol: "terminal.fill", fill: controller.pausedForBattery ? AppColors.ground : AppColors.mint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(hold.label)
                    .font(.mono(10.5, weight: .semibold))
                    .foregroundStyle(AppColors.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    Text("From the command line · \(Countdown.words(timeline.date.timeIntervalSince(hold.since)))")
                        .font(.mono(9))
                        .foregroundStyle(AppColors.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button {
                controller.release(pid: hold.pid)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(AppColors.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Stop keeping awake for this (it keeps running)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .card()
    }
}

enum ScheduleText {
    static let initials = ["S", "M", "T", "W", "T", "F", "S"]

    static func time(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "Weekdays 09:00 to 17:00", "Every day, all day"
    static func summary(_ t: TriggerSettings) -> String {
        let days: String
        switch t.scheduleDays {
        case [2, 3, 4, 5, 6]: days = "Weekdays"
        case [1, 7]: days = "Weekends"
        case Set(1...7): days = "Every day"
        case []: return "No days chosen"
        default:
            let names = Calendar.current.shortWeekdaySymbols
            days = t.scheduleDays.sorted { (($0 + 5) % 7) < (($1 + 5) % 7) }.map { names[$0 - 1] }.joined(separator: " ")
        }
        if t.scheduleStart == t.scheduleEnd { return "\(days), all day" }
        return "\(days) \(time(t.scheduleStart)) to \(time(t.scheduleEnd))"
    }
}
