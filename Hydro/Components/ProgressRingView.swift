import SwiftUI

/// Circular animated progress indicator with an interactive liquid water interior
/// that fills with hydration progress and tilts/sloshes with device orientation and motion.
struct ProgressRingView: View {
    let currentMl: Double
    let targetMl: Double
    var ringSize: CGFloat = 220
    var lineWidth: CGFloat = 22

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue
    @ScaledMetric(relativeTo: .largeTitle) private var scaledNumberSize: CGFloat = 42
    @ScaledMetric(relativeTo: .title3) private var scaledIconSize: CGFloat = 28

    @StateObject private var motionObserver = WaterMotionObserver()
    @State private var animatedProgress: Double

    init(
        currentMl: Double,
        targetMl: Double,
        ringSize: CGFloat = 220,
        lineWidth: CGFloat = 22
    ) {
        self.currentMl = currentMl
        self.targetMl = targetMl
        self.ringSize = ringSize
        self.lineWidth = lineWidth
        _animatedProgress = State(
            initialValue: HydrationCalculator.clampedProgress(totalMl: currentMl, goalMl: targetMl)
        )
    }

    private var effectiveRingSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? min(ringSize + 36, 268) : ringSize
    }

    private var effectiveLineWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? max(lineWidth - 2, 18) : lineWidth
    }

    private var innerDiameter: CGFloat {
        max(0, effectiveRingSize - effectiveLineWidth)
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

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var currentDisplayParts: HydrationVolumeFormatter.DisplayParts {
        HydrationVolumeFormatter.displayParts(amountMl: currentMl, preference: volumeUnitPreference)
    }

    private var targetDisplayText: String {
        HydrationVolumeFormatter.format(amountMl: targetMl, preference: volumeUnitPreference)
    }

    private var remainingDisplayText: String {
        HydrationVolumeFormatter.format(amountMl: remainingMl, preference: volumeUnitPreference)
    }

    var body: some View {
        ZStack {
            // Interior animated water vessel responding to intake level, orientation, and device motion
            LiquidWaterFillView(
                progress: animatedProgress,
                isGoalReached: isGoalReached,
                motionState: motionObserver.state,
                diameter: innerDiameter,
                reduceMotion: reduceMotion
            )

            // Subtle radial scrim behind typography to keep numbers legible over water in Light & Dark Mode
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.appBackground.opacity(animatedProgress > 0.35 ? 0.72 : 0.25),
                            Color.appBackground.opacity(animatedProgress > 0.35 ? 0.34 : 0.0),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: centerContentMaxWidth * 0.72
                    )
                )
                .frame(width: innerDiameter, height: innerDiameter)
                .allowsHitTesting(false)

            // Background ring track
            Circle()
                .stroke(
                    Color.cyan.opacity(0.18),
                    style: StrokeStyle(lineWidth: effectiveLineWidth, lineCap: .round)
                )

            // Animated outer progress ring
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
                .animation(
                    reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.75),
                    value: clampedProgress
                )

            // Subtle inner glass rim highlight
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.45),
                            Color.cyan.opacity(0.15),
                            Color.white.opacity(0.20)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
                .frame(width: innerDiameter, height: innerDiameter)
                .allowsHitTesting(false)

            // Center details
            VStack(spacing: 4) {
                Image(systemName: isGoalReached ? "checkmark.seal.fill" : "drop.fill")
                    .font(.system(size: min(scaledIconSize, 34), weight: .semibold))
                    .foregroundStyle(isGoalReached ? Color.green : Color.blue)
                    .symbolEffect(.bounce, value: isGoalReached)

                Text(currentDisplayParts.valueText)
                    .font(.system(size: min(scaledNumberSize, 52), weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text("/ \(targetDisplayText)")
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
                        ZStack {
                            Capsule()
                                .fill(Color.appBackground.opacity(0.72))
                            Capsule()
                                .fill(isGoalReached ? Color.green.opacity(0.20) : Color.blue.opacity(0.16))
                        }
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
                    Text(L10n.string("\(remainingDisplayText) left"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: centerContentMaxWidth)
        }
        .frame(width: effectiveRingSize, height: effectiveRingSize)
        .onAppear {
            animatedProgress = clampedProgress
            motionObserver.start(reduceMotion: reduceMotion)
        }
        .onDisappear {
            motionObserver.stop()
        }
        .onChange(of: clampedProgress) { _, newProgress in
            if reduceMotion {
                animatedProgress = newProgress
            } else {
                withAnimation(.spring(response: 0.65, dampingFraction: 0.78)) {
                    animatedProgress = newProgress
                }
            }
        }
        .onChange(of: reduceMotion) { _, newReduceMotion in
            if newReduceMotion {
                motionObserver.stop()
            } else {
                motionObserver.start(reduceMotion: false)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                motionObserver.start(reduceMotion: reduceMotion)
            } else if newPhase == .background || newPhase == .inactive {
                motionObserver.stop()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(
            isGoalReached
            ? "\(L10n.string("\(HydrationVolumeFormatter.accessibleVolume(amountMl: currentMl, preference: volumeUnitPreference)) of \(HydrationVolumeFormatter.accessibleVolume(amountMl: targetMl, preference: volumeUnitPreference)), \(percentage) percent")). \(L10n.string("Goal Reached!"))"
            : "\(L10n.string("\(HydrationVolumeFormatter.accessibleVolume(amountMl: currentMl, preference: volumeUnitPreference)) of \(HydrationVolumeFormatter.accessibleVolume(amountMl: targetMl, preference: volumeUnitPreference)), \(percentage) percent")). \(L10n.string("\(remainingDisplayText) left"))"
        )
    }
}

// MARK: - Liquid Water Simulation View

private struct LiquidWaterFillView: View {
    let progress: Double
    let isGoalReached: Bool
    let motionState: WaterMotionState
    let diameter: CGFloat
    let reduceMotion: Bool

    @State private var animationOrigin = Date.now

    private var clampedProgress: Double {
        min(1.0, max(0.0, progress))
    }

    private var containerSize: CGFloat {
        diameter * 1.7
    }

    private var circleBottomInset: CGFloat {
        (containerSize - diameter) / 2
    }

    var body: some View {
        ZStack {
            // Soft aqua glass backdrop inside the ring
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.hydroCyan.opacity(0.05),
                            Color.hydroBlue.opacity(0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            if clampedProgress > 0.001, diameter > 0 {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { context in
                    let elapsed = reduceMotion ? 0.0 : max(0.0, context.date.timeIntervalSince(animationOrigin))
                    let phase = elapsed * 1.35 + (reduceMotion ? 0.0 : motionState.agitationPhase)
                    let crestScale = clampedProgress >= 0.99 ? 0.35 : 1.0
                    let baseAmplitude = diameter * (0.015 + 0.024 * motionState.waveEnergy) * crestScale
                    let overshoot = clampedProgress >= 0.995 ? 0.05 : 0.0
                    let fillHeight = circleBottomInset + diameter * (clampedProgress + overshoot)

                    ZStack(alignment: .bottom) {
                        // Back wave layer for depth
                        WaterRingWaveShape(
                            phase: phase * 0.78 + 1.9,
                            amplitude: baseAmplitude * 0.85,
                            frequency: 1.65,
                            fillHeight: fillHeight
                        )
                        .fill(
                            LinearGradient(
                                colors: isGoalReached
                                    ? [Color.mint.opacity(0.32), Color.green.opacity(0.36)]
                                    : [Color.hydroTeal.opacity(0.30), Color.hydroBlue.opacity(0.38)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Front primary water layer
                        WaterRingWaveShape(
                            phase: phase,
                            amplitude: baseAmplitude,
                            frequency: 1.35,
                            fillHeight: fillHeight
                        )
                        .fill(
                            LinearGradient(
                                colors: isGoalReached
                                    ? [Color.mint.opacity(0.45), Color.green.opacity(0.55)]
                                    : [Color.hydroCyan.opacity(0.42), Color.hydroBlue.opacity(0.56)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Luminous surface meniscus highlight
                        WaterRingWaveCrestShape(
                            phase: phase,
                            amplitude: baseAmplitude,
                            frequency: 1.35,
                            fillHeight: fillHeight
                        )
                        .stroke(
                            isGoalReached ? Color.mint.opacity(0.85) : Color.cyan.opacity(0.80),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )

                        // Subtle rising bubbles inside the water column
                        if clampedProgress >= 0.14 && !reduceMotion {
                            WaterBubblesOverlay(
                                time: elapsed,
                                diameter: diameter,
                                containerSize: containerSize,
                                bottomInset: circleBottomInset,
                                waterSpan: diameter * clampedProgress
                            )
                            .mask(
                                WaterRingWaveShape(
                                    phase: phase,
                                    amplitude: baseAmplitude,
                                    frequency: 1.35,
                                    fillHeight: fillHeight
                                )
                            )
                        }
                    }
                    .frame(width: containerSize, height: containerSize)
                    .rotationEffect(.radians(motionState.surfaceAngleRadians))
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .allowsHitTesting(false)
    }
}

private struct WaterBubblesOverlay: View {
    let time: TimeInterval
    let diameter: CGFloat
    let containerSize: CGFloat
    let bottomInset: CGFloat
    let waterSpan: CGFloat

    private struct BubbleSpec {
        let xFraction: CGFloat
        let size: CGFloat
        let speed: Double
        let offset: Double
    }

    private let bubbles: [BubbleSpec] = [
        BubbleSpec(xFraction: -0.26, size: 5.5, speed: 0.24, offset: 0.10),
        BubbleSpec(xFraction: 0.18, size: 4.0, speed: 0.31, offset: 0.45),
        BubbleSpec(xFraction: -0.06, size: 6.5, speed: 0.19, offset: 0.72),
        BubbleSpec(xFraction: 0.30, size: 4.5, speed: 0.27, offset: 0.88)
    ]

    var body: some View {
        ZStack {
            ForEach(Array(bubbles.enumerated()), id: \.offset) { _, bubble in
                let cycle = (time * bubble.speed + bubble.offset).truncatingRemainder(dividingBy: 1.0)
                let yOffset = -(bottomInset + CGFloat(cycle) * max(12, waterSpan * 0.88))
                let xOffset = bubble.xFraction * diameter + CGFloat(sin(time * 2.2 + bubble.offset * 6.0)) * 3.0
                let opacity = sin(cycle * .pi) * 0.42

                Circle()
                    .fill(Color.white.opacity(max(0, opacity)))
                    .frame(width: bubble.size, height: bubble.size)
                    .offset(x: xOffset, y: yOffset)
            }
        }
        .frame(width: containerSize, height: containerSize, alignment: .bottom)
    }
}

private struct WaterRingWaveShape: Shape {
    var phase: Double
    var amplitude: CGFloat
    var frequency: CGFloat
    var fillHeight: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(phase, fillHeight) }
        set {
            phase = newValue.first
            fillHeight = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 48
        let surfaceY = rect.maxY - fillHeight

        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in 0...steps {
            let progress = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + progress * rect.width
            let y = surfaceY + sin(Double(progress * frequency) * .pi * 2.0 + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct WaterRingWaveCrestShape: Shape {
    var phase: Double
    var amplitude: CGFloat
    var frequency: CGFloat
    var fillHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 48
        let surfaceY = rect.maxY - fillHeight

        for i in 0...steps {
            let progress = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + progress * rect.width
            let y = surfaceY + sin(Double(progress * frequency) * .pi * 2.0 + phase) * amplitude
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

#Preview {
    VStack(spacing: 32) {
        ProgressRingView(currentMl: 500, targetMl: 2000)
        ProgressRingView(currentMl: 1450, targetMl: 2000)
        ProgressRingView(currentMl: 2250, targetMl: 2000)
    }
    .padding()
}
