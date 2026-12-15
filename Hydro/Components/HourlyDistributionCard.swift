import SwiftUI
import Charts

/// Displays the 24-hour hydration intake distribution and highlights peak drinking hours
/// derived locally by `StatisticsEngine` and `HabitLearningEngine`.
struct HourlyDistributionCard: View {
    let hourlyDistribution: [Int: Double]
    let peakHours: [Int]
    let hasHabitProfileData: Bool
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private struct HourEntry: Identifiable {
        let hour: Int
        let totalMl: Double
        let isPeak: Bool

        var id: Int { hour }
    }

    private var entries: [HourEntry] {
        let peakSet = Set(peakHours)
        return (0..<24).map { hour in
            HourEntry(
                hour: hour,
                totalMl: max(0, hourlyDistribution[hour] ?? 0),
                isPeak: peakSet.contains(hour)
            )
        }
    }

    private var hasAnyData: Bool {
        entries.contains { $0.totalMl > 0 }
    }

    private var peakHoursSummary: String? {
        guard !peakHours.isEmpty else { return nil }
        let formatted = peakHours.sorted().prefix(3).map { ReminderScheduler.formattedHour($0) }
        return formatted.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("Hourly Distribution"))
                        .font(.headline)

                    if let peakSummary = peakHoursSummary, hasHabitProfileData {
                        Text(L10n.string("Peak hours: \(peakSummary)"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.string("Total water intake by hour of day"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if hasHabitProfileData && !peakHours.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.caption2)
                        Text(L10n.string("Peak"))
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.hydroTeal.opacity(0.15)))
                    .foregroundStyle(Color.hydroTeal)
                }
            }

            if hasAnyData {
                Chart(entries) { entry in
                    BarMark(
                        x: .value(L10n.string("Hour"), entry.hour),
                        y: .value(L10n.string("Intake"), entry.totalMl)
                    )
                    .foregroundStyle(
                        entry.isPeak
                            ? LinearGradient(colors: [.hydroTeal, .hydroCyan], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(colors: [.hydroBlue.opacity(0.75), .hydroCyan.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    )
                    .cornerRadius(3, style: .continuous)
                }
                .chartXScale(domain: -0.5...23.5)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                        AxisTick()
                        if let hour = value.as(Int.self) {
                            AxisValueLabel {
                                Text(ReminderScheduler.formattedHour(hour))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                        AxisTick()
                        if let ml = value.as(Double.self) {
                            AxisValueLabel {
                                Text(HydrationVolumeFormatter.format(amountMl: ml, preference: volumeUnitPreference, compact: true))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 170)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.string("Hourly hydration distribution chart"))
                .accessibilityValue(chartAccessibilityValue)

                if !peakHours.isEmpty {
                    HStack(spacing: 14) {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.caption2)
                                .foregroundStyle(Color.hydroTeal)
                            Text(L10n.string("Peak hydration hours"))
                        }
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.hydroBlue.opacity(0.75))
                                .frame(width: 8, height: 8)
                            Text(L10n.string("Other hours"))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.title3)
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text(L10n.string("Log water across the day to reveal your hourly hydration rhythm."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
    }

    private var chartAccessibilityValue: String {
        let activeHours = entries.filter { $0.totalMl > 0 }
        guard let topHour = activeHours.max(by: { $0.totalMl < $1.totalMl }) else {
            return L10n.string("No hourly intake recorded")
        }
        let topHourFormatted = ReminderScheduler.formattedHour(topHour.hour)
        let volumeText = HydrationVolumeFormatter.accessibleVolume(amountMl: topHour.totalMl, preference: volumeUnitPreference)
        if let peakSummary = peakHoursSummary, hasHabitProfileData {
            return L10n.string("Highest hour at \(topHourFormatted) with \(volumeText). Peak hours: \(peakSummary).")
        }
        return L10n.string("Highest hour at \(topHourFormatted) with \(volumeText).")
    }
}

#Preview {
    HourlyDistributionCard(
        hourlyDistribution: [8: 500, 10: 750, 13: 1100, 16: 650, 20: 450],
        peakHours: [10, 13, 16],
        hasHabitProfileData: true
    )
    .padding()
}
