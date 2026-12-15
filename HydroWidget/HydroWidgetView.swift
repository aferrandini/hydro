import SwiftUI
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

/// Renders Hydro's interactive Home Screen widgets (`.systemSmall`, `.systemMedium`, `.systemLarge`)
/// and Lock Screen widgets (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`).
struct HydroWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    let entry: HydroTimelineEntry

    private var unitPreference: VolumeUnitPreference {
        HydroWidgetStore.preferredVolumeUnit()
    }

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

    private var isAccentedOrVibrant: Bool {
        widgetRenderingMode == .accented || widgetRenderingMode == .vibrant
    }

    private var primaryForegroundColor: Color {
        isAccentedOrVibrant ? .primary : .white
    }

    private var secondaryForegroundColor: Color {
        isAccentedOrVibrant ? .secondary : .white.opacity(0.75)
    }

    private var mutedForegroundColor: Color {
        isAccentedOrVibrant ? .secondary : .white.opacity(0.62)
    }

    private var accentForegroundColor: Color {
        if isAccentedOrVibrant {
            return .primary
        }
        return isGoalReached ? Color(red: 0.53, green: 1.0, blue: 0.88) : .cyan
    }

    private var formattedTotal: String {
        HydrationVolumeFormatter.format(amountMl: Double(totalMl), preference: unitPreference)
    }

    private var formattedGoal: String {
        HydrationVolumeFormatter.format(amountMl: Double(goalMl), preference: unitPreference)
    }

    private var formattedRemaining: String {
        HydrationVolumeFormatter.format(amountMl: Double(remainingMl), preference: unitPreference)
    }

    private var formattedPair: String {
        HydrationVolumeFormatter.formatPair(
            currentMl: Double(totalMl),
            targetMl: Double(goalMl),
            preference: unitPreference
        )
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
            if isLockScreenFamily || !showsContainerBackground {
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

    // MARK: - Small Widget (StandBy & Home Screen optimized)

    private var smallView: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(L10n.string("Hydro"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(secondaryForegroundColor)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(percentage)%")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentForegroundColor)
                    .widgetAccentable()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            WaterGlassView(progress: progress, isGoalReached: isGoalReached)
                .frame(maxWidth: 74, maxHeight: 74)

            Text(formattedPair)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryForegroundColor.opacity(isAccentedOrVibrant ? 1.0 : 0.94))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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
                        .foregroundStyle(secondaryForegroundColor)

                    Spacer()

                    Text("\(percentage)%")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentForegroundColor)
                        .widgetAccentable()
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(formattedTotal)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(primaryForegroundColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Text(L10n.string("Goal: \(formattedGoal) / day"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(secondaryForegroundColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                progressBar(height: 5)

                if let lastLog {
                    let lastAmountText = HydrationVolumeFormatter.format(
                        amountMl: lastLog.amountMl,
                        preference: unitPreference,
                        signed: true,
                        compact: true
                    )
                    HStack(spacing: 5) {
                        Image(systemName: lastLog.containerIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isAccentedOrVibrant ? Color.primary : Color.cyan)
                            .widgetAccentable()

                        Text("\(lastLog.containerName) · \(lastAmountText)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(primaryForegroundColor.opacity(isAccentedOrVibrant ? 1.0 : 0.88))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Spacer(minLength: 4)

                        Text(lastLog.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 10, weight: .regular, design: .rounded))
                            .foregroundStyle(mutedForegroundColor)
                    }
                } else if isGoalReached {
                    Label(L10n.string("Goal Reached!"), systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(accentForegroundColor)
                        .widgetAccentable()
                } else {
                    Text(L10n.string("\(formattedRemaining) left"))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(primaryForegroundColor.opacity(isAccentedOrVibrant ? 0.9 : 0.80))
                        .lineLimit(1)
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
                            .foregroundStyle(secondaryForegroundColor)

                        Spacer()

                        Text("\(percentage)%")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(accentForegroundColor)
                            .widgetAccentable()
                    }

                    Text(formattedPair)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(primaryForegroundColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    progressBar(height: 6)

                    // Smart Pace Row
                    paceStatusRow
                }
            }

            Divider()
                .overlay(Color.white.opacity(isAccentedOrVibrant ? 0.22 : 0.14))

            // Recent Logs Section (up to 3)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.string("Today's Logs"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(secondaryForegroundColor)

                if recentLogs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "drop")
                            .font(.caption)
                            .foregroundStyle(mutedForegroundColor)
                        Text(L10n.string("No intake logged yet today"))
                            .font(.caption)
                            .foregroundStyle(secondaryForegroundColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                } else {
                    ForEach(recentLogs.prefix(3)) { log in
                        let logAmountText = HydrationVolumeFormatter.format(
                            amountMl: log.amountMl,
                            preference: unitPreference,
                            signed: true,
                            compact: true
                        )
                        HStack(spacing: 8) {
                            Image(systemName: log.containerIcon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isAccentedOrVibrant ? Color.primary : Color.cyan)
                                .frame(width: 18)
                                .widgetAccentable()

                            Text(log.containerName)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(primaryForegroundColor.opacity(isAccentedOrVibrant ? 1.0 : 0.92))
                                .lineLimit(1)

                            Spacer()

                            Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(mutedForegroundColor)

                            Text(logAmountText)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isAccentedOrVibrant ? Color.primary : Color(red: 0.53, green: 1.0, blue: 0.88))
                                .frame(minWidth: 58, alignment: .trailing)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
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
        let accessibleProgress = L10n.string(
            "\(HydrationVolumeFormatter.accessibleVolume(amountMl: Double(totalMl), preference: unitPreference)) of \(HydrationVolumeFormatter.accessibleVolume(amountMl: Double(goalMl), preference: unitPreference)), \(percentage) percent"
        )
        return Gauge(value: progress, in: 0...1) {
            Image(systemName: isGoalReached ? "checkmark" : "drop.fill")
        } currentValueLabel: {
            Text("\(percentage)%")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(accessibleProgress)
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: isGoalReached ? "checkmark.seal.fill" : "drop.fill")
                    .font(.caption2.weight(.semibold))
                    .widgetAccentable()
                Text("\(percentage)% · \(formattedPair)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            ProgressView(value: progress, total: 1.0)
                .progressViewStyle(.linear)
                .widgetAccentable()

            if isGoalReached {
                Text(L10n.string("Goal Reached!"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(L10n.string("\(formattedRemaining) left"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryInlineView: some View {
        Label("\(percentage)% · \(formattedTotal)", systemImage: isGoalReached ? "checkmark.circle.fill" : "drop.fill")
    }

    // MARK: - Shared Helpers

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { barGeo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(isAccentedOrVibrant ? 0.22 : 0.16))

                Capsule()
                    .fill(
                        isAccentedOrVibrant
                            ? AnyShapeStyle(Color.white)
                            : AnyShapeStyle(
                                LinearGradient(
                                    colors: isGoalReached
                                        ? [Color.green, Color.mint]
                                        : [Color.cyan, Color.blue],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    )
                    .frame(width: max(4, barGeo.size.width * progress))
                    .widgetAccentable()
            }
        }
        .frame(height: height)
    }

    @ViewBuilder
    private var paceStatusRow: some View {
        if let pace = entry.snapshot.paceStatus {
            let delta = (entry.snapshot.deltaMl ?? 0).rounded()
            let deltaString = HydrationVolumeFormatter.format(
                amountMl: delta,
                preference: unitPreference,
                signed: true,
                compact: true
            )
            HStack(spacing: 5) {
                Image(systemName: paceIcon(for: pace))
                    .font(.caption2)
                    .foregroundStyle(isAccentedOrVibrant ? Color.primary : paceTint(for: pace))
                    .widgetAccentable()

                Text(pace.localizedTitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(isAccentedOrVibrant ? Color.primary : paceTint(for: pace))
                    .lineLimit(1)

                if let expected = entry.snapshot.expectedMl {
                    let expectedText = HydrationVolumeFormatter.format(
                        amountMl: expected.rounded(),
                        preference: unitPreference,
                        compact: true
                    )
                    Text("· \(expectedText) (\(deltaString))")
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(secondaryForegroundColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        } else if isGoalReached {
            Label(L10n.string("Goal Reached!"), systemImage: "checkmark.seal.fill")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(accentForegroundColor)
                .widgetAccentable()
        } else {
            Text(L10n.string("\(formattedRemaining) left"))
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(primaryForegroundColor.opacity(isAccentedOrVibrant ? 0.9 : 0.80))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func interactiveQuickButton(amountMl: Int, icon: String) -> some View {
        #if canImport(AppIntents)
        let labelText = HydrationVolumeFormatter.format(
            amountMl: Double(amountMl),
            preference: unitPreference,
            signed: true,
            compact: true
        )
        Button(intent: LogWaterAmountIntent(amountMl: Double(amountMl))) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isAccentedOrVibrant ? Color.primary : Color.cyan)
                    .widgetAccentable()

                Text(labelText)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(primaryForegroundColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isAccentedOrVibrant ? 0.08 : 0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isAccentedOrVibrant ? Color.white.opacity(0.42) : Color.cyan.opacity(0.32),
                        lineWidth: isAccentedOrVibrant ? 1.2 : 1
                    )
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
