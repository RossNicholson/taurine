import SwiftUI

/// The big card at the top: what's keeping the Mac awake, how long is left,
/// and the buttons to start, add time or stop
struct StatusCard: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        if let timer = controller.timer {
            TimerCard(timer: timer, others: controller.reasons.filter { $0.source != .timer })
        } else if controller.pausedForBattery {
            BatteryCard(percent: controller.power.percent)
        } else if controller.isAwake {
            AutomaticCard(reasons: controller.reasons)
        } else {
            SleepingCard()
        }
    }
}

private struct SleepingCard: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Mascot(mood: .sleepy, size: 52, disc: Color.white.opacity(0.5))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your Mac can sleep")
                        .font(.display(24, relativeTo: .title))
                        .textCase(.uppercase)
                    Text(prefs.defaultLength == .forever
                         ? "Crack one open and it stays awake until you stop it."
                         : "Crack one open and it stays awake for \(prefs.defaultLength.label).")
                        .font(.mono(10))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            PillButton(title: "Crack one open", symbol: "bolt.fill", circle: AppColors.butter) {
                controller.start()
            }
            .fixedSize()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pastelCard(AppColors.butter)
    }
}

private struct TimerCard: View {
    @EnvironmentObject private var controller: AwakeController
    let timer: AwakeTimer
    let others: [Reason]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let now = timeline.date
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Awake")
                            .font(.display(17, relativeTo: .headline))
                            .textCase(.uppercase)
                            .opacity(0.7)
                        Spacer()
                        if let ends = timer.ends {
                            Text("until \(ends.formatted(date: .omitted, time: .shortened))")
                                .font(.mono(10, weight: .semibold))
                        }
                    }
                    if let left = timer.remaining(at: now) {
                        Text(Countdown.clock(left))
                            .font(.display(44, relativeTo: .largeTitle))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .accessibilityLabel("\(Countdown.words(left)) left")
                        MeterBar(fraction: timer.fractionLeft(at: now), fill: AppColors.ink, height: 9)
                    } else {
                        Text("Until you stop it")
                            .font(.display(30, relativeTo: .title))
                            .textCase(.uppercase)
                        Text("For \(Countdown.words(now.timeIntervalSince(timer.started))) so far")
                            .font(.mono(10))
                    }
                }
            }
            if !others.isEmpty {
                Text("Also: \(TriggerEvaluator.list(others.map(\.text)))")
                    .font(.mono(9.5))
                    .opacity(0.75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if timer.ends != nil {
                    GhostButton(title: "+30m") { controller.extend(by: 30 * 60) }
                        .help("Add 30 minutes")
                    GhostButton(title: "+1h") { controller.extend(by: 3600) }
                        .help("Add an hour")
                }
                Spacer(minLength: 0)
                PillButton(title: "Stop", symbol: "xmark", circle: AppColors.coral) {
                    controller.stop()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pastelCard(AppColors.mint)
    }
}

/// Awake because of triggers or `taurine while`, with no timer
private struct AutomaticCard: View {
    @EnvironmentObject private var controller: AwakeController
    let reasons: [Reason]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Mascot(mood: .awake, size: 48, disc: Color.white.opacity(0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kept awake")
                        .font(.display(24, relativeTo: .title))
                        .textCase(.uppercase)
                    Text("Back to normal when these stop.")
                        .font(.mono(10))
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(reasons) { reason in
                    HStack(spacing: 7) {
                        Image(systemName: symbol(for: reason))
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 14)
                        Text(reason.text)
                            .font(.mono(10.5, weight: .semibold))
                        if reason.windingDown {
                            Text("finishing up")
                                .font(.mono(9))
                                .opacity(0.6)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            HStack(spacing: 8) {
                PillButton(title: "Crack one open", symbol: "bolt.fill", circle: AppColors.butter) {
                    controller.start()
                }
                .help("Start a timer too, so it stays awake after these stop")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pastelCard(AppColors.periwinkle)
    }

    private func symbol(for reason: Reason) -> String {
        switch reason.source {
        case .timer: "timer"
        case .command: "terminal"
        case .trigger(let kind): kind.symbol
        }
    }
}

private struct BatteryCard: View {
    @EnvironmentObject private var controller: AwakeController
    let percent: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Mascot(mood: .sleepy, size: 52, disc: Color.white.opacity(0.5), snores: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Saving battery")
                        .font(.display(24, relativeTo: .title))
                        .textCase(.uppercase)
                    Text("The battery is at \(percent ?? 0)%, so triggers are paused until you plug in.")
                        .font(.mono(10))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            PillButton(title: "Keep awake anyway", symbol: "bolt.fill", circle: AppColors.butter) {
                controller.start()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pastelCard(AppColors.coral)
    }
}

/// "Keep awake for": the lengths, and a custom length or end time
struct LengthPicker: View {
    @EnvironmentObject private var controller: AwakeController
    @State private var custom = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Keep awake for")
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Preferences.lengths, id: \.self) { length in
                    LengthChip(title: chipTitle(length), selected: false) {
                        controller.start(length)
                    }
                    .help(length == .forever ? "Until you stop it" : "Keep awake for \(length.label)")
                }
                LengthChip(title: "Other", selected: custom, symbol: custom ? "chevron.up" : "chevron.down") {
                    withAnimation(.easeInOut(duration: 0.15)) { custom.toggle() }
                }
                .help("A length of your own, or until a time")
            }
            if custom {
                CustomLength { custom = false }
            }
        }
    }

    private func chipTitle(_ length: Length) -> String {
        switch length {
        case .forever: return "∞"
        case .seconds(let seconds): return seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
        }
    }
}

private struct LengthChip: View {
    let title: String
    var selected: Bool
    var symbol: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.mono(title == "∞" ? 14 : 11, weight: .semibold))
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 7, weight: .bold))
                }
            }
            .foregroundStyle(selected ? AppColors.onSolid : AppColors.text)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(selected ? AppColors.solid : (hovering ? AppColors.surfaceHover : AppColors.surface),
                        in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}

/// A length of your own (hours and minutes), or an end time
private struct CustomLength: View {
    enum Mode: Hashable { case length, until }

    @EnvironmentObject private var controller: AwakeController
    let done: () -> Void
    @State private var mode: Mode = .length
    @State private var hours = 3
    @State private var minutes = 0
    @State private var until = Calendar.current.date(byAdding: .hour, value: 2, to: Date()) ?? Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PillPicker(selection: $mode, options: [.length, .until], track: AppColors.ground) {
                $0 == .length ? "For" : "Until"
            }
            switch mode {
            case .length:
                HStack(spacing: 14) {
                    stepper("h", value: $hours, range: 0...72, step: 1)
                    stepper("min", value: $minutes, range: 0...55, step: 5)
                    Spacer(minLength: 0)
                }
            case .until:
                HStack {
                    DatePicker("Until", selection: $until, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .font(.mono(12))
                        .fixedSize()
                    Text(untilNote)
                        .font(.mono(9.5))
                        .foregroundStyle(AppColors.secondaryText)
                    Spacer(minLength: 0)
                }
            }
            PillButton(title: "Start", symbol: "bolt.fill", circle: AppColors.butter) {
                switch mode {
                case .length:
                    let total = hours * 3600 + minutes * 60
                    guard total > 0 else { return }
                    controller.start(.seconds(total))
                case .until:
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: until)
                    controller.start(until: ClockTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0).next(after: Date()))
                }
                done()
            }
            .disabled(mode == .length && hours == 0 && minutes == 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var untilNote: String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: until)
        let next = ClockTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0).next(after: Date())
        return Calendar.current.isDateInToday(next) ? "today" : "tomorrow"
    }

    private func stepper(_ unit: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        HStack(spacing: 4) {
            Text("\(value.wrappedValue)")
                .font(.display(26, relativeTo: .title))
                .monospacedDigit()
                .frame(minWidth: 30, alignment: .trailing)
            Text(unit)
                .font(.mono(10))
                .foregroundStyle(AppColors.secondaryText)
            Stepper(unit, value: value, in: range, step: step)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}
