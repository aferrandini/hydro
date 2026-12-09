import SwiftUI

/// Circular animated progress indicator displaying daily hydration against target.
struct ProgressRingView: View {
    let currentMl: Double
    let targetMl: Double
    var ringSize: CGFloat = 220
    var lineWidth: CGFloat = 22

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var scaledNumberSize: CGFloat = 42
    @ScaledMetric(relativeTo: .title3) private var scaledIconSize: CGFloat = 28

    private var effectiveRingSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? min(ringSize + 36, 268) : ringSize
    }

    private var effectiveLineWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? max(lineWidth - 2, 18) : lineWidth
    }

    private var centerContentMaxWidth: CGFloat {
        max(110, effectiveRingSize - effectiveLineWidth * 2 - 20)
    }

    private var clampedProgress: Double {
        HydrationCalculator.clampedProgress(totalMl: currentMl, goalMl: targetMl)
    }

    private var percentage: Int {
        HydrationCalculator.percentage(totalMl: currentMl, goalMl: targetMl)
    }

    private var isGoalReached: Bool {
        HydrationCalculator.isGoalMet(totalMl: currentMl, goalMl: targetMl)
    }

    private var remainingMl: Double {
        HydrationCalculator.remainingMl(totalMl: currentMl, goalMl: targetMl)
    }

    var body: some View {
        ZStack {
            // Background track
            Circle()
                .stroke(
                    Color.cyan.opacity(0.15),
                    style: StrokeStyle(lineWidth: effectiveLineWidth, lineCap: .round)
                )

            // Animated progress ring
            Circle()
                .trim(from: 0.0, to: CGFloat(clampedProgress))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: Color.hydroRingColors(isGoalReached: isGoalReached)),
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: effectiveLineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.75), value: clampedProgress)

            // Center details
            VStack(spacing: 4) {
                Image(systemName: isGoalReached ? "checkmark.seal.fill" : "drop.fill")
                    .font(.system(size: min(scaledIconSize, 34), weight: .semibold))
                    .foregroundStyle(isGoalReached ? Color.green : Color.blue)
                    .symbolEffect(.bounce, value: isGoalReached)

                Text("\(Int(currentMl))")
                    .font(.system(size: min(scaledNumberSize, 52), weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(L10n.string("/ \(Int(targetMl)) ml"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                // Percentage pill
                Text("\(percentage)%")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(isGoalReached ? Color.green.opacity(0.18) : Color.blue.opacity(0.15))
                    )
                    .foregroundStyle(isGoalReached ? Color.green : Color.blue)
                    .lineLimit(1)

                // Remaining or completed message
                if isGoalReached {
                    Text(L10n.string("Goal Reached!"))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Text(L10n.string("\(Int(remainingMl)) ml left"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: centerContentMaxWidth)
        }
        .frame(width: effectiveRingSize, height: effectiveRingSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(
            isGoalReached
            ? "\(L10n.string("\(Int(currentMl)) of \(Int(targetMl)) milliliters, \(percentage) percent")). \(L10n.string("Goal Reached!"))"
            : "\(L10n.string("\(Int(currentMl)) of \(Int(targetMl)) milliliters, \(percentage) percent")). \(L10n.string("\(Int(remainingMl)) ml left"))"
        )
    }
}

#Preview {
    VStack(spacing: 40) {
        ProgressRingView(currentMl: 1250, targetMl: 2000)
        ProgressRingView(currentMl: 2250, targetMl: 2000)
    }
    .padding()
}
