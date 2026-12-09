import SwiftUI
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

/// Renders Hydro's interactive Home Screen widgets (`.systemSmall`, `.systemMedium`, `.systemLarge`)
/// and Lock Screen widgets (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`).
struct HydroWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HydroTimelineEntry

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

    private var recentLogs: [WidgetLogSummary] {
        entry.snapshot.effectiveRecentLogs(referenceDate: entry.date)
    }

    private var lastLog: WidgetLogSummary? {
        entry.snapshot.effectiveLastLog(referenceDate: entry.date)
    }

    private var isLockScreenFamily: Bool {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            return true
        default:
            return false
        }
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            case .accessoryCircular:
                accessoryCircularView
            case .accessoryRectangular:
                accessoryRectangularView
            case .accessoryInline:
                accessoryInlineView
            default:
                smallView
            }
        }
        .containerBackground(for: .widget) {
            if isLockScreenFamily {
                Color.clear
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.18, blue: 0.35),
                        Color(red: 0.03, green: 0.09, blue: 0.18)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    // MARK: - Small Widget

    private var smallView: some View {
        VStack(spacing: 6) {
            HStack {
                Text(L10n.string("Hydro"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))

                Spacer()

                Text("\(percentage)%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(isGoalReached ? Color(red: 0.53, green: 1.0, blue: 0.88) : Color.cyan)
            }

            WaterGlassView(progress: progress, isGoalReached: isGoalReached)
                .frame(maxWidth: 74, maxHeight: 74)

            Text("\(totalMl) / \(goalMl) ml")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(2)
    }

    // MARK: - Medium Widget (Glass + Progress + Last Log)

    private var mediumView: some View {
        HStack(spacing: 14) {
            WaterGlassView(progress: progress, isGoalReached: isGoalReached)
                .frame(width: 90, height: 90)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.string("Hydro"))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))

                    Spacer()

                    Text("\(percentage)%")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(isGoalReached ? Color(red: 0.53, green: 1.0, blue: 0.88) : Color.cyan)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.string("\(totalMl) ml"))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(L10n.string("Goal: \(goalMl) ml / day"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.70))
                        .lineLimit(1)
                }

                progressBar(height: 5)

                if let lastLog {
                    HStack(spacing: 5) {
                        Image(systemName: lastLog.containerIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.cyan)

                        Text("\(lastLog.containerName) · +\(Int(lastLog.amountMl)) ml")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(lastLog.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 10, weight: .regular, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                } else if isGoalReached {
                    Label(L10n.string("Goal Reached!"), systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 0.53, green: 1.0, blue: 0.88))
                } else {
                    Text(L10n.string("\(remainingMl) ml left"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.80))
                }
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Large Widget (Glass + Pace + Recent Logs + Interactive Quick-Add)

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top Hero Row
            HStack(spacing: 14) {
                WaterGlassView(progress: progress, isGoalReached: isGoalReached)
                    .frame(width: 84, height: 84)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L10n.string("Hydro"))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))

                        Spacer()

                        Text("\(percentage)%")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(isGoalReached ? Color(red: 0.53, green: 1.0, blue: 0.88) : Color.cyan)
                    }

                    Text("\(totalMl) / \(goalMl) ml")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    progressBar(height: 6)

                    // Smart Pace Row
                    paceStatusRow
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.14))

            // Recent Logs Section (up to 3)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.string("Today's Logs"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))

                if recentLogs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "drop")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                        Text(L10n.string("No intake logged yet today"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                } else {
                    ForEach(recentLogs.prefix(3)) { log in
                        HStack(spacing: 8) {
                            Image(systemName: log.containerIcon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.cyan)
                                .frame(width: 18)

                            Text(log.containerName)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)

                            Spacer()

                            Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(.white.opacity(0.60))

                            Text("+\(Int(log.amountMl)) ml")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.53, green: 1.0, blue: 0.88))
                                .frame(minWidth: 54, alignment: .trailing)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Spacer(minLength: 0)

            // Interactive Quick-Add Buttons (iOS 17+ WidgetKit AppIntent)
            HStack(spacing: 8) {
                interactiveQuickButton(amountMl: 250, icon: "drop.fill")
                interactiveQuickButton(amountMl: 500, icon: "waterbottle.fill")
                interactiveQuickButton(amountMl: 750, icon: "flask.fill")
            }
        }
        .padding(4)
    }

    // MARK: - Lock Screen Variants

    private var accessoryCircularView: some View {
        Gauge(value: progress, in: 0...1) {
            Image(systemName: isGoalReached ? "checkmark" : "drop.fill")
        } currentValueLabel: {
            Text("\(percentage)%")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircular)
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(L10n.string("\(totalMl) of \(goalMl) milliliters, \(percentage) percent"))
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: isGoalReached ? "checkmark.seal.fill" : "drop.fill")
                    .font(.caption2.weight(.semibold))
                Text("\(percentage)% · \(totalMl)/\(goalMl) ml")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            ProgressView(value: progress, total: 1.0)
                .progressViewStyle(.linear)

            if isGoalReached {
                Text(L10n.string("Goal Reached!"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(L10n.string("\(remainingMl) ml left"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryInlineView: some View {
        Label("\(percentage)% · \(totalMl) ml", systemImage: isGoalReached ? "checkmark.circle.fill" : "drop.fill")
    }

    // MARK: - Shared Helpers

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { barGeo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.16))

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isGoalReached
                                ? [Color.green, Color.mint]
                                : [Color.cyan, Color.blue],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(4, barGeo.size.width * progress))
            }
        }
        .frame(height: height)
    }

    @ViewBuilder
    private var paceStatusRow: some View {
        if let pace = entry.snapshot.paceStatus {
            let delta = Int((entry.snapshot.deltaMl ?? 0).rounded())
            let deltaString = delta >= 0 ? "+\(delta) ml" : "\(delta) ml"
            HStack(spacing: 5) {
                Image(systemName: paceIcon(for: pace))
                    .font(.caption2)
                    .foregroundStyle(paceTint(for: pace))

                Text(pace.localizedTitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(paceTint(for: pace))

                if let expected = entry.snapshot.expectedMl {
                    Text("· \(Int(expected.rounded())) ml (\(deltaString))")
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        } else if isGoalReached {
            Label(L10n.string("Goal Reached!"), systemImage: "checkmark.seal.fill")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.53, green: 1.0, blue: 0.88))
        } else {
            Text(L10n.string("\(remainingMl) ml left"))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.80))
        }
    }

    @ViewBuilder
    private func interactiveQuickButton(amountMl: Int, icon: String) -> some View {
        #if canImport(AppIntents)
        Button(intent: LogWaterAmountIntent(amountMl: Double(amountMl))) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.cyan)

                Text("+\(amountMl) ml")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.cyan.opacity(0.32), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        #endif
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

    private func paceTint(for status: PaceStatus) -> Color {
        switch status {
        case .ahead:
            return Color(red: 0.53, green: 1.0, blue: 0.88)
        case .onTrack:
            return .cyan
        case .slightlyBehind:
            return .orange
        case .behind:
            return Color(red: 0.65, green: 0.72, blue: 1.0)
        }
    }
}
