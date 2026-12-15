import SwiftUI

/// Explains how Hydro's on-device habit learning works, the user's current confidence level,
/// and exactly what data is analyzed locally to personalize pace and predictions.
struct HabitLearningInfoView: View {
    let habitProfile: HabitProfile
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var confidencePercentage: Int {
        Int((habitProfile.confidenceScore * 100.0).rounded())
    }

    private var confidenceColor: Color {
        switch habitProfile.confidence {
        case .insufficient:
            return .secondary
        case .low:
            return .orange
        case .medium:
            return .hydroBlue
        case .high:
            return .green
        }
    }

    private var confidenceIcon: String {
        switch habitProfile.confidence {
        case .insufficient:
            return "hourglass"
        case .low:
            return "gauge.with.dots.needle.33percent"
        case .medium:
            return "gauge.with.dots.needle.67percent"
        case .high:
            return "checkmark.seal.fill"
        }
    }

    private var formattedTypicalStart: String? {
        guard let totalMinutes = habitProfile.typicalFirstIntakeMinutesFromMidnight else { return nil }
        let hour = totalMinutes / 60
        let minute = totalMinutes % 60
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        if let date = Calendar.current.date(from: components) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    var body: some View {
        Form {
            confidenceSection
            learnedSummarySection
            howItWorksSection
            dataUsedSection
            privacySection
        }
        .navigationTitle(L10n.string("How Learning Works"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    // MARK: - 1. Confidence Level

    private var confidenceSection: some View {
        Section {
            HStack {
                Label {
                    Text(L10n.string("Current Confidence"))
                } icon: {
                    Image(systemName: confidenceIcon)
                        .foregroundStyle(confidenceColor)
                }

                Spacer()

                Text(habitProfile.confidence.localizedLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(confidenceColor)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.string("Confidence Score"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(confidencePercentage)%")
                        .font(.subheadline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(confidenceColor)
                }

                ProgressView(value: habitProfile.confidenceScore)
                    .tint(confidenceColor)
            }
            .padding(.vertical, 4)

            HStack {
                Text(L10n.string("Active Days (60d window)"))
                Spacer()
                Text("\(habitProfile.activeDaysCount) / 21")
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text(L10n.string("Logged Entries (60d window)"))
                Spacer()
                Text("\(habitProfile.totalLogsCount) / 60")
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                confidenceTierRow(
                    title: IntelligenceConfidence.insufficient.localizedLabel,
                    detail: L10n.string("< 5 active days or < 10 entries"),
                    color: .secondary
                )
                confidenceTierRow(
                    title: IntelligenceConfidence.low.localizedLabel,
                    detail: L10n.string("Score below 45%"),
                    color: .orange
                )
                confidenceTierRow(
                    title: IntelligenceConfidence.medium.localizedLabel,
                    detail: L10n.string("Score 45% to 74%"),
                    color: .hydroBlue
                )
                confidenceTierRow(
                    title: IntelligenceConfidence.high.localizedLabel,
                    detail: L10n.string("Score 75% or higher"),
                    color: .green
                )
            }
            .padding(.vertical, 4)
        } header: {
            Text(L10n.string("Confidence Level"))
        } footer: {
            Text(L10n.string("Confidence combines active day coverage (60%, up to 21 days) and log density (40%, up to 60 entries). It requires at least 5 active days and 10 entries before making predictions."))
        }
    }

    // MARK: - 2. Live Learned Profile (when sufficient)

    @ViewBuilder
    private var learnedSummarySection: some View {
        if habitProfile.hasSufficientData {
            Section {
                if let startText = formattedTypicalStart {
                    HStack {
                        Text(L10n.string("Typical Start Time"))
                        Spacer()
                        Text(startText)
                            .foregroundStyle(.secondary)
                    }
                }

                if !habitProfile.peakHours.isEmpty {
                    HStack {
                        Text(L10n.string("Learned Peak Hours"))
                        Spacer()
                        Text(
                            habitProfile.peakHours
                                .sorted()
                                .prefix(3)
                                .map { ReminderScheduler.formattedHour($0) }
                                .joined(separator: ", ")
                        )
                        .foregroundStyle(.secondary)
                    }
                }

                if let medianInterval = habitProfile.medianIntervalMinutes {
                    HStack {
                        Text(L10n.string("Typical Interval"))
                        Spacer()
                        Text(L10n.string("\(Int(medianInterval.rounded())) min"))
                            .foregroundStyle(.secondary)
                    }
                }

                if let emaDaily = habitProfile.emaDailyIntakeMl {
                    HStack {
                        Text(L10n.string("Recent Daily Trend"))
                        Spacer()
                        Text(HydrationVolumeFormatter.format(
                            amountMl: emaDaily,
                            preference: VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
                        ))
                            .fontDesign(.rounded)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(L10n.string("What Hydro Has Learned"))
            }
        }
    }

    // MARK: - 3. How Learning Works

    private var howItWorksSection: some View {
        Section {
            infoRow(
                icon: "calendar.badge.clock",
                color: .hydroBlue,
                title: L10n.string("60-Day Rolling Analysis"),
                description: L10n.string("Hydro reviews up to 60 days of local history using deterministic statistics—no cloud AI or guesswork.")
            )

            infoRow(
                icon: "chart.line.uptrend.xyaxis",
                color: .hydroTeal,
                title: L10n.string("Pace & Completion Forecast"),
                description: L10n.string("Compares today's intake against your active hours and blends your current pace with your learned hourly rhythm to estimate goal completion calmly.")
            )

            infoRow(
                icon: "bell.and.waves.left.and.right.fill",
                color: .indigo,
                title: L10n.string("Smart Reminder Timing"),
                description: L10n.string("When Smart Reminders are enabled, your typical start time and pace help avoid unnecessary alerts when you are already ahead.")
            )
        } header: {
            Text(L10n.string("How Learning Works"))
        }
    }

    // MARK: - 4. Data Used & How

    private var dataUsedSection: some View {
        Section {
            infoRow(
                icon: "clock.fill",
                color: .orange,
                title: L10n.string("Entry Timestamps"),
                description: L10n.string("Analyzes the hour and weekday of each log to find your median start time, intervals between drinks, peak hours, and weekday vs. weekend habits.")
            )

            infoRow(
                icon: "drop.fill",
                color: .hydroCyan,
                title: L10n.string("Intake Volumes (ml)"),
                description: L10n.string("Aggregates milliliters per hour and day, applying an exponential moving average (30% weight on recent days) to adapt naturally if your routine changes.")
            )

            infoRow(
                icon: "target",
                color: .green,
                title: L10n.string("Daily Goal & Active Hours"),
                description: L10n.string("Uses your target amount and active schedule to compute expected progress and verify whether estimated completion fits in your day.")
            )
        } header: {
            Text(L10n.string("Data Used & Processing"))
        } footer: {
            Text(L10n.string("Container names, device motion, and personal identifiers are never used for habit learning."))
        }
    }

    // MARK: - 5. Privacy

    private var privacySection: some View {
        Section {
            HStack {
                Label {
                    Text(L10n.string("Processing Location"))
                } icon: {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                }
                Spacer()
                Text(L10n.string("100% On-Device"))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.string("Privacy"))
        } footer: {
            Text(L10n.string("All hydration pattern analysis happens locally on your device. Nothing is sent to external servers."))
        }
    }

    // MARK: - Helpers

    private func confidenceTierRow(title: String, detail: String, color: Color) -> some View {
        HStack {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption.weight(.semibold))
            Spacer()
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func infoRow(icon: String, color: Color, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 24, alignment: .center)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    NavigationStack {
        HabitLearningInfoView(
            habitProfile: HabitLearningEngine.analyze(
                logs: (0..<12).flatMap { dayOffset in
                    let base = Calendar.current.date(byAdding: .day, value: -dayOffset, to: .now)!
                    return [
                        HydrationLogSample(timestamp: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: base)!, amountMl: 300),
                        HydrationLogSample(timestamp: Calendar.current.date(bySettingHour: 13, minute: 0, second: 0, of: base)!, amountMl: 500),
                        HydrationLogSample(timestamp: Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: base)!, amountMl: 450)
                    ]
                },
                referenceDate: .now
            )
        )
    }
}
