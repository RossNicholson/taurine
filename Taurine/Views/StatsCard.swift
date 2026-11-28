import SwiftUI

/// "This week": how long Taurine kept the Mac awake on each of the last 7 days
struct StatsCard: View {
    @EnvironmentObject private var controller: AwakeController
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let days = Stats.lastDays(7, from: controller.awakeSeconds, now: timeline.date)
            let total = days.reduce(0) { $0 + $1.seconds }
            let most = max(days.map(\.seconds).max() ?? 0, 3600)
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "This week")
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Stats.duration(total))
                            .font(.display(26, relativeTo: .title))
                            .textCase(.uppercase)
                            .foregroundStyle(AppColors.text)
                        Text("kept awake in 7 days")
                            .font(.mono(9))
                            .foregroundStyle(AppColors.secondaryText)
                    }
                    Spacer(minLength: 4)
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                            VStack(spacing: 3) {
                                Capsule()
                                    .fill(index == days.count - 1 ? AppColors.mint : AppColors.periwinkle)
                                    .overlay(Capsule().strokeBorder(AppColors.ink.opacity(0.15)))
                                    .frame(width: 11, height: max(4, 46 * day.seconds / most))
                                Text(initial(day.date))
                                    .font(.mono(8, weight: .semibold))
                                    .foregroundStyle(AppColors.secondaryText)
                            }
                            .help("\(day.date.formatted(.dateTime.weekday(.wide))): \(Stats.duration(day.seconds))")
                        }
                    }
                    .frame(height: 62, alignment: .bottom)
                }
                .padding(12)
                .card()
            }
        }
    }

    private func initial(_ date: Date) -> String {
        let weekday = Calendar.current.component(.weekday, from: date)
        return ScheduleText.initials[weekday - 1]
    }
}
