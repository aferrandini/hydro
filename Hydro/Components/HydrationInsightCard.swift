import SwiftUI

/// Compact, calm intelligence card presenting current pace, elapsed time since last drink,
/// and predicted completion time (only when reliable) without cluttering Today's dashboard.
struct HydrationInsightCard: View {
    let pace: PaceEvaluation
    let prediction: GoalPrediction
    let lastIntakeDate: Date?
    let now: Date
    var adaptiveEvaluation: AdaptiveGoalEvaluation? = nil
    var onApplyAdaptiveGoal: (() -> Void)? = nil
    var onDismissAdaptiveGoal: (() -> Void)? = nil
    var onResetAdaptiveGoal: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var statusColor: Color {
        switch pace.status {
        case .ahead:
            return .green
        case .onTrack:
            return .hydroBlue
        case .slightlyBehind:
            return .orange
        case .behind:
            return .indigo
        }
    }

    private var statusIcon: String {
        switch pace.status {
        case .ahead:
            return "sparkles"
        case .onTrack:
            return "checkmark.circle.fill"
        case .slightlyBehind:
            return "clock.fill"
        case .behind:
            return "drop.circle.fill"
        }
    }

    private var formattedDelta: String {
        HydrationVolumeFormatter.format(
            amountMl: pace.deltaMl.rounded(),
            preference: volumeUnitPreference,
            signed: true
        )
    }

    private var lastIntakeDescription: String {
        guard let lastIntakeDate else {
            return L10n.string("No intake today")
        }
        let elapsedSeconds = max(0, now.timeIntervalSince(lastIntakeDate))
        let totalMinutes = Int(elapsedSeconds / 60.0)
        if totalMinutes < 1 {
            return L10n.string("Just now")
        } else if totalMinutes < 60 {
            return L10n.string("\(totalMinutes) min ago")
        } else {
            let hours = totalMinutes / 60
            let mins = totalMinutes % 60
            if mins == 0 {
                return L10n.string("\(hours) h ago")
            }
            return L10n.string("\(hours) h \(mins) min ago")
        }
    }

    private var calmMessage: String {
        if pace.isGoalReached {
            return L10n.string("Daily goal reached. Keep sipping comfortably whenever you feel thirsty.")
        }
        if !pace.isWithinActiveWindow && now < pace.activeWindowStart {
            return L10n.string("Your active hydration window hasn't started yet. Enjoy a calm start to your day.")
        }
        switch pace.status {
        case .ahead:
            return L10n.string("You're comfortably ahead of schedule. Keep a steady, relaxed pace.")
        case .onTrack:
            return L10n.string("You're right on pace for your daily goal. Small, regular sips work best.")
        case .slightlyBehind:
            return L10n.string("A bit below your usual rhythm—have a glass of water when it suits you.")
        case .behind:
            return L10n.string("Whenever you have a moment, a glass of water will gently help you catch up.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            paceSummaryBlock
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(L10n.string("Hydration Pace")): \(pace.status.localizedTitle)")
                .accessibilityValue(accessibilitySummary)

            if let adaptive = adaptiveEvaluation {
                if adaptive.hasPendingSuggestion {
                    adaptiveSuggestionBanner(for: adaptive)
                } else if adaptive.isAppliedToday && adaptive.appliedAdjustmentMl > 0 {
                    adaptiveActiveBadge(for: adaptive)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(statusColor.opacity(0.16), lineWidth: 1)
        )
    }

    private var paceSummaryBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header row: Pace title + Status badge
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.subheadline)
                        .foregroundStyle(statusColor)
                    Text(L10n.string("Hydration Pace"))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Image(systemName: statusIcon)
                        .font(.caption2)
                    Text(pace.status.localizedTitle)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(statusColor.opacity(0.14)))
                .foregroundStyle(statusColor)
            }

            // Adaptive metrics strip (stacks cleanly under Accessibility Dynamic Type)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    metricColumn(
                        title: L10n.string("Expected Now"),
                        value: HydrationVolumeFormatter.format(amountMl: pace.expectedMl, preference: volumeUnitPreference),
                        subtitle: formattedDelta,
                        subtitleColor: pace.deltaMl >= 0 ? .green : .secondary
                    )

                    metricColumn(
                        title: L10n.string("Last Intake"),
                        value: lastIntakeDescription,
                        subtitle: nil,
                        subtitleColor: .secondary
                    )

                    if prediction.status == .predicted, let eta = prediction.predictedCompletionDate {
                        metricColumn(
                            title: L10n.string("Est. Goal Time"),
                            value: eta.formatted(date: .omitted, time: .shortened),
                            subtitle: prediction.reliability.localizedLabel,
                            subtitleColor: .secondary
                        )
                    }
                }
            } else {
                HStack(spacing: 12) {
                    metricColumn(
                        title: L10n.string("Expected Now"),
                        value: HydrationVolumeFormatter.format(amountMl: pace.expectedMl, preference: volumeUnitPreference),
                        subtitle: formattedDelta,
                        subtitleColor: pace.deltaMl >= 0 ? .green : .secondary
                    )

                    Divider()
                        .frame(height: 30)

                    metricColumn(
                        title: L10n.string("Last Intake"),
                        value: lastIntakeDescription,
                        subtitle: nil,
                        subtitleColor: .secondary
                    )

                    if prediction.status == .predicted, let eta = prediction.predictedCompletionDate {
                        Divider()
                            .frame(height: 30)

                        metricColumn(
                            title: L10n.string("Est. Goal Time"),
                            value: eta.formatted(date: .omitted, time: .shortened),
                            subtitle: prediction.reliability.localizedLabel,
                            subtitleColor: .secondary
                        )
                    }
                }
            }

            // Calm, supportive guidance line
            Text(calmMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func adaptiveSuggestionBanner(for adaptive: AdaptiveGoalEvaluation) -> some View {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                let suggestedText = HydrationVolumeFormatter.format(
                    amountMl: adaptive.suggestedAdjustmentMl,
                    preference: volumeUnitPreference,
                    signed: true
                )
                Text(L10n.string("Suggested Boost: \(suggestedText)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if !adaptiveBreakdown(for: adaptive).isEmpty {
                    Text(adaptiveBreakdown(for: adaptive))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                Button {
                    onApplyAdaptiveGoal?()
                } label: {
                    Text(L10n.string("Apply Today"))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.orange))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    onDismissAdaptiveGoal?()
                } label: {
                    Text(L10n.string("Dismiss"))
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.tertiaryAppFill))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
    }

    @ViewBuilder
    private func adaptiveActiveBadge(for adaptive: AdaptiveGoalEvaluation) -> some View {
        Divider()
        HStack(spacing: 8) {
            Image(systemName: "bolt.circle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                let appliedText = HydrationVolumeFormatter.format(
                    amountMl: adaptive.appliedAdjustmentMl,
                    preference: volumeUnitPreference,
                    signed: true
                )
                let baseText = HydrationVolumeFormatter.format(
                    amountMl: adaptive.baseGoalMl,
                    preference: volumeUnitPreference
                )
                Text(L10n.string("Adaptive Goal Active: \(appliedText)"))
                    .font(.caption.weight(.semibold))
                Text(L10n.string("Base \(baseText) · Resets at 00:00"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if onResetAdaptiveGoal != nil {
                Button {
                    onResetAdaptiveGoal?()
                } label: {
                    Text(L10n.string("Reset"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func adaptiveBreakdown(for adaptive: AdaptiveGoalEvaluation) -> String {
        var parts: [String] = []
        if adaptive.workoutBonusMl > 0 {
            let text = HydrationVolumeFormatter.format(amountMl: adaptive.workoutBonusMl, preference: volumeUnitPreference, signed: true)
            parts.append(L10n.string("\(text) Workout"))
        }
        if adaptive.weatherBonusMl > 0 {
            let text = HydrationVolumeFormatter.format(amountMl: adaptive.weatherBonusMl, preference: volumeUnitPreference, signed: true)
            parts.append(L10n.string("\(text) Heat"))
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        var parts = [
            "\(L10n.string("Expected Now")): \(HydrationVolumeFormatter.accessibleVolume(amountMl: pace.expectedMl, preference: volumeUnitPreference)), \(formattedDelta)",
            "\(L10n.string("Last Intake")): \(lastIntakeDescription)"
        ]
        if prediction.status == .predicted, let eta = prediction.predictedCompletionDate {
            parts.append("\(L10n.string("Est. Goal Time")): \(eta.formatted(date: .omitted, time: .shortened))")
        }
        parts.append(calmMessage)
        return parts.joined(separator: ". ")
    }

    private func metricColumn(
        title: String,
        value: String,
        subtitle: String?,
        subtitleColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Text(value)
                .font(.footnote.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if let subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(subtitleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    let now = Date.now
    let pace = HydrationPaceEngine.evaluate(
        dailyGoalMl: 2000,
        startHour: 8,
        endHour: 22,
        now: now,
        actualIntakeMl: 1100
    )
    let prediction = GoalPrediction(
        status: .predicted,
        predictedCompletionDate: now.addingTimeInterval(3 * 3600),
        estimatedRemainingMinutes: 180,
        remainingMl: 900,
        effectiveHourlyRateMl: 300,
        reliability: .medium
    )
    return HydrationInsightCard(
        pace: pace,
        prediction: prediction,
        lastIntakeDate: now.addingTimeInterval(-42 * 60),
        now: now
    )
    .padding()
}
