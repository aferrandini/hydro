import SwiftUI

/// Animated launch splash screen featuring a falling droplet, expanding water ripples,
/// and a liquid-filled Hydro emblem that transitions smoothly into `MainTabView`.
struct SplashScreenView: View {
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var fillLevel: CGFloat = 0.0
    @State private var dropletOffsetY: CGFloat = -54
    @State private var dropletScale: CGFloat = 0.65
    @State private var dropletOpacity: Double = 0.0
    @State private var emblemScale: CGFloat = 0.90
    @State private var rippleOneScale: CGFloat = 0.72
    @State private var rippleOneOpacity: Double = 0.0
    @State private var rippleTwoScale: CGFloat = 0.72
    @State private var rippleTwoOpacity: Double = 0.0
    @State private var textOpacity: Double = 0.0
    @State private var textOffsetY: CGFloat = 10
    @State private var isDismissing = false

    private let emblemSize: CGFloat = 116

    var body: some View {
        ZStack {
            // Seamless backdrop matching UILaunchScreen + soft aquatic aura
            Color.appBackground
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color.hydroCyan.opacity(0.16),
                    Color.hydroBlue.opacity(0.06),
                    Color.clear
                ],
                center: .center,
                startRadius: 24,
                endRadius: 280
            )
            .ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    // Expanding concentric water ripples
                    Circle()
                        .stroke(Color.hydroCyan.opacity(0.55), lineWidth: 2.0)
                        .frame(width: emblemSize, height: emblemSize)
                        .scaleEffect(rippleOneScale)
                        .opacity(rippleOneOpacity)

                    Circle()
                        .stroke(Color.hydroBlue.opacity(0.45), lineWidth: 1.5)
                        .frame(width: emblemSize, height: emblemSize)
                        .scaleEffect(rippleTwoScale)
                        .opacity(rippleTwoOpacity)

                    // Liquid-filled circular emblem
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.hydroCyan.opacity(0.12),
                                        Color.hydroBlue.opacity(0.20)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )

                        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { context in
                            let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate
                            let wavePhase = t * 3.0

                            ZStack {
                                SplashWaveShape(
                                    phase: wavePhase * 0.8 + 1.8,
                                    amplitude: reduceMotion ? 0 : 4.5,
                                    fillProgress: fillLevel
                                )
                                .fill(Color.hydroTeal.opacity(0.45))

                                SplashWaveShape(
                                    phase: wavePhase,
                                    amplitude: reduceMotion ? 0 : 5.5,
                                    fillProgress: fillLevel
                                )
                                .fill(
                                    LinearGradient(
                                        colors: [Color.hydroCyan, Color.hydroBlue],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                            }
                        }

                        // Glass rim highlight
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.65),
                                        Color.hydroCyan.opacity(0.35)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2.2
                            )

                        // Falling droplet emblem
                        Image(systemName: "drop.fill")
                            .font(.system(size: 46, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, Color.white.opacity(0.90)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .shadow(color: Color.hydroBlue.opacity(0.35), radius: 8, y: 4)
                            .scaleEffect(dropletScale)
                            .offset(y: dropletOffsetY)
                            .opacity(dropletOpacity)
                    }
                    .frame(width: emblemSize, height: emblemSize)
                    .clipShape(Circle())
                    .shadow(color: Color.hydroBlue.opacity(0.22), radius: 18, y: 8)
                    .scaleEffect(emblemScale)
                }

                VStack(spacing: 4) {
                    Text(L10n.string("Hydro"))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text(L10n.string("Daily Hydration"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .opacity(textOpacity)
                .offset(y: textOffsetY)
            }
            .scaleEffect(isDismissing ? 1.05 : 1.0)
            .opacity(isDismissing ? 0.0 : 1.0)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            dismiss()
        }
        .task {
            await runAnimationSequence()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("Hydro"))
    }

    @MainActor
    private func runAnimationSequence() async {
        if reduceMotion {
            fillLevel = 0.78
            dropletOffsetY = 0
            dropletScale = 1.0
            dropletOpacity = 1.0
            emblemScale = 1.0
            textOpacity = 1.0
            textOffsetY = 0
            try? await Task.sleep(for: .milliseconds(450))
            dismiss()
            return
        }

        // 1. Droplet falls in and emblem settles
        withAnimation(.spring(response: 0.48, dampingFraction: 0.68)) {
            dropletOffsetY = 0
            dropletScale = 1.0
            dropletOpacity = 1.0
            emblemScale = 1.0
        }

        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return }

        // 2. Water fills up + first ripple + brand title
        withAnimation(.spring(response: 0.85, dampingFraction: 0.76)) {
            fillLevel = 0.78
        }

        rippleOneOpacity = 0.65
        withAnimation(.easeOut(duration: 0.95)) {
            rippleOneScale = 1.85
            rippleOneOpacity = 0.0
        }

        withAnimation(.easeOut(duration: 0.45)) {
            textOpacity = 1.0
            textOffsetY = 0
        }

        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }

        // 3. Second harmonic ripple
        rippleTwoOpacity = 0.50
        withAnimation(.easeOut(duration: 0.95)) {
            rippleTwoScale = 2.05
            rippleTwoOpacity = 0.0
        }

        try? await Task.sleep(for: .milliseconds(1050))
        guard !Task.isCancelled else { return }

        dismiss()
    }

    @MainActor
    private func dismiss() {
        guard !isDismissing else { return }
        withAnimation(.easeInOut(duration: 0.32)) {
            isDismissing = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(340))
            onFinished()
        }
    }
}

private struct SplashWaveShape: Shape {
    var phase: Double
    var amplitude: CGFloat
    var fillProgress: CGFloat

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(phase, fillProgress) }
        set {
            phase = newValue.first
            fillProgress = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard fillProgress > 0.001 else { return path }

        let steps = 40
        let waterTopY = rect.height * (1.0 - min(1.0, max(0.0, fillProgress)))

        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in 0...steps {
            let progress = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + progress * rect.width
            let y = waterTopY + sin(Double(progress) * .pi * 2.4 + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    SplashScreenView(onFinished: {})
}
