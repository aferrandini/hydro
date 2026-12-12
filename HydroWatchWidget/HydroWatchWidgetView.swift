import SwiftUI
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

/// Renders Hydro's Apple Watch complications (`.accessoryCircular`, `.accessoryCorner`, `.accessoryInline`)
/// and interactive Smart Stack card (`.accessoryRectangular` with fixed `+250 ml` quick-add).
struct HydroWatchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HydroWatchTimelineEntry

    private var totalMl: Int {
        Int(entry.snapshot.effectiveTotalMl(referenceDate: entry.date).rounded())
    }

    private var goalMl: Int {
        Int(entry.snapshot.dailyGoalMl.rounded())
    }

    private var percentage: Int {
        entry.snapshot.percentage(referenceDate: entry.date)
    }

    private var progress: Double {
        entry.snapshot.progressFraction(referenceDate: entry.date)
    }

    private var remainingMl: Int {
        Int(entry.snapshot.remainingMl(referenceDate: entry.date).rounded())
    }

    private var isGoalReached: Bool {
        entry.snapshot.isGoalReached(referenceDate: entry.date)
    }

    private var formattedConsumedVolume: String {
        if totalMl >= 1000 {
            return String(format: "%.1f L", Double(totalMl) / 1000.0)
        }
        return "\(totalMl) ml"
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryCorner:
                cornerView
            case .accessoryRectangular:
                rectangularSmartStackView
            case .accessoryInline:
                inlineView
            default:
                circularView
            }
        }
        .containerBackground(.clear, for: .widget)
    }

    // MARK: - Watch Face Complications (Informational)

    private var circularView: some View {
        Gauge(value: progress, in: 0...1) {
            Image(systemName: isGoalReached ? "checkmark" : "drop.fill")
        } currentValueLabel: {
            Text("\(percentage)%")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircular)
        .tint(isGoalReached ? .green : .cyan)
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(L10n.string("\(totalMl) of \(goalMl) milliliters, \(percentage) percent"))
    }

    private var cornerView: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: isGoalReached ? "checkmark" : "drop.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isGoalReached ? .green : .cyan)
                Text("\(percentage)%")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.7)
            }
        }
        .widgetCurvesContent()
        .widgetLabel {
            Gauge(value: progress, in: 0...1) {
                Text(formattedConsumedVolume)
            } currentValueLabel: {
                Text(formattedConsumedVolume)
            }
            .tint(isGoalReached ? .green : .cyan)
        }
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(L10n.string("\(totalMl) of \(goalMl) milliliters, \(percentage) percent"))
    }

    private var inlineView: some View {
        Label("\(percentage)% · \(formattedConsumedVolume)", systemImage: isGoalReached ? "checkmark.circle.fill" : "drop.fill")
    }

    // MARK: - Smart Stack (Interactive Rectangular)

    private var rectangularSmartStackView: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header: Drop + Percentage + Pace / Remaining
            HStack(spacing: 4) {
                Image(systemName: isGoalReached ? "checkmark.seal.fill" : "drop.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isGoalReached ? .green : .cyan)

                Text("\(percentage)%")
                    .font(.system(size: 12, weight: .bold, design: .rounded))

                Spacer(minLength: 4)

                if let pace = entry.snapshot.paceStatus {
                    HStack(spacing: 2) {
                        Image(systemName: paceIcon(for: pace))
                            .font(.system(size: 9))
                        Text(pace.localizedTitle)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(paceColor(for: pace))
                } else if isGoalReached {
                    Text(L10n.string("Goal Reached!"))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                } else {
                    Text(L10n.string("\(remainingMl) ml left"))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            ProgressView(value: progress, total: 1.0)
                .progressViewStyle(.linear)
                .tint(isGoalReached ? .green : .cyan)

            // Bottom row: Volume readout + Interactive +250 ml button
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(totalMl) / \(goalMl) ml")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if !isGoalReached {
                        Text(L10n.string("\(remainingMl) ml left"))
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                #if canImport(AppIntents)
                Button(intent: LogWatch250MlIntent()) {
                    Text("+250 ml")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .accessibilityLabel(L10n.string("Log 250 ml from Watch"))
                #endif
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paceIcon(for status: PaceStatus) -> String {
        switch status {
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

    private func paceColor(for status: PaceStatus) -> Color {
        switch status {
        case .ahead:
            return .green
        case .onTrack:
            return .cyan
        case .slightlyBehind:
            return .orange
        case .behind:
            return .blue
        }
    }
}
