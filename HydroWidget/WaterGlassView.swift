import SwiftUI
import WidgetKit

/// Vector water tumbler graphic that fills smoothly according to daily hydration progress (0.0...1.0).
struct WaterGlassView: View {
    @Environment(\.widgetRenderingMode) private var widgetRenderingMode

    let progress: Double
    var isGoalReached: Bool = false

    private var clampedProgress: Double {
        min(1.0, max(0.0, progress))
    }

    private var isAccentedOrVibrant: Bool {
        widgetRenderingMode == .accented || widgetRenderingMode == .vibrant
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let topWidth = w * 0.78
            let botWidth = w * 0.56
            let glassHeight = h * 0.86
            let topY = h * 0.08
            let botY = topY + glassHeight
            let wallInset = w * 0.055
            let baseHeight = h * 0.055

            ZStack {
                // Soft glass interior backdrop
                TaperedGlassShape(topWidth: topWidth, bottomWidth: botWidth)
                    .fill(Color.white.opacity(isAccentedOrVibrant ? 0.05 : 0.08))
                    .frame(width: w, height: glassHeight)
                    .position(x: w / 2, y: topY + glassHeight / 2)

                // Clipped water fill inside the inner glass walls
                if clampedProgress > 0 {
                    ZStack(alignment: .bottom) {
                        // Inner water column height mapped to 0...100%
                        let innerHeight = max(0, glassHeight - baseHeight - (h * 0.03))
                        let fillHeight = innerHeight * clampedProgress

                        // Back subtle wave layer
                        WaterWaveFillShape(phaseOffset: 1.4, amplitude: max(1.5, h * 0.015))
                            .fill(
                                isAccentedOrVibrant
                                    ? Color.white.opacity(0.45)
                                    : Color(red: 0.0, green: 0.57, blue: 0.88).opacity(0.75)
                            )
                            .frame(width: w, height: fillHeight + (h * 0.02))
                            .offset(y: -baseHeight)

                        // Front glowing water gradient
                        WaterWaveFillShape(phaseOffset: 0.3, amplitude: max(1.5, h * 0.015))
                            .fill(
                                isAccentedOrVibrant
                                    ? LinearGradient(
                                        colors: [Color.white.opacity(0.95), Color.white.opacity(0.70)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    : LinearGradient(
                                        colors: isGoalReached
                                            ? [
                                                Color(red: 0.18, green: 0.91, blue: 0.88),
                                                Color(red: 0.0, green: 0.48, blue: 0.90)
                                            ]
                                            : [
                                                Color(red: 0.11, green: 0.87, blue: 0.94),
                                                Color(red: 0.0, green: 0.43, blue: 0.90)
                                            ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                            )
                            .frame(width: w, height: fillHeight + (h * 0.02))
                            .offset(y: -baseHeight)

                        // Rising subtle bubbles when enough water is present
                        if clampedProgress >= 0.15 {
                            bubblesOverlay(width: w, fillHeight: fillHeight, baseOffset: baseHeight)
                        }
                    }
                    .frame(width: w, height: glassHeight, alignment: .bottom)
                    .clipShape(
                        TaperedGlassShape(
                            topWidth: topWidth - wallInset * 2,
                            bottomWidth: botWidth - wallInset * 2
                        )
                        .inset(by: 1)
                    )
                    .position(x: w / 2, y: topY + glassHeight / 2)
                    .widgetAccentable()
                }

                // Thick glass base highlight
                TaperedBaseShape(
                    topWidth: botWidth + (topWidth - botWidth) * (baseHeight / glassHeight),
                    bottomWidth: botWidth
                )
                .fill(Color.white.opacity(isAccentedOrVibrant ? 0.18 : 0.24))
                .frame(width: w, height: baseHeight)
                .position(x: w / 2, y: botY - baseHeight / 2)

                // Left vertical specular glass reflection
                SpecularHighlightShape(topWidth: topWidth, bottomWidth: botWidth, glassHeight: glassHeight)
                    .fill(Color.white.opacity(isAccentedOrVibrant ? 0.14 : 0.22))
                    .frame(width: w, height: glassHeight)
                    .position(x: w / 2, y: topY + glassHeight / 2)

                // Crisp outer glass rim
                TaperedGlassShape(topWidth: topWidth, bottomWidth: botWidth)
                    .stroke(
                        isAccentedOrVibrant
                            ? Color.white.opacity(0.92)
                            : (isGoalReached ? Color(red: 0.85, green: 1.0, blue: 0.97) : Color.white.opacity(0.85)),
                        style: StrokeStyle(
                            lineWidth: isAccentedOrVibrant ? max(2.4, w * 0.048) : max(2.0, w * 0.042),
                            lineJoin: .round
                        )
                    )
                    .frame(width: w, height: glassHeight)
                    .position(x: w / 2, y: topY + glassHeight / 2)

                // 100% completion sparkle accent
                if isGoalReached {
                    Image(systemName: "sparkle")
                        .font(.system(size: max(10, w * 0.16), weight: .bold))
                        .foregroundStyle(isAccentedOrVibrant ? Color.white : Color(red: 0.53, green: 1.0, blue: 0.88))
                        .position(x: w / 2 + topWidth / 2 + w * 0.05, y: topY)
                        .widgetAccentable()
                }
            }
        }
        .aspectRatio(1.0, contentMode: .fit)
    }

    @ViewBuilder
    private func bubblesOverlay(width: CGFloat, fillHeight: CGFloat, baseOffset: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.45))
                .frame(width: max(2.5, width * 0.045))
                .offset(x: -width * 0.08, y: -baseOffset - fillHeight * 0.30)

            Circle()
                .fill(Color.white.opacity(0.38))
                .frame(width: max(3.0, width * 0.055))
                .offset(x: width * 0.07, y: -baseOffset - fillHeight * 0.55)

            if clampedProgress >= 0.40 {
                Circle()
                    .fill(Color.white.opacity(0.42))
                    .frame(width: max(2.0, width * 0.038))
                    .offset(x: -width * 0.02, y: -baseOffset - fillHeight * 0.72)
            }
        }
    }
}

// MARK: - Vector Shapes

private struct TaperedGlassShape: InsettableShape {
    let topWidth: CGFloat
    let bottomWidth: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> TaperedGlassShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let topHalf = max(0, topWidth / 2 - insetAmount)
        let botHalf = max(0, bottomWidth / 2 - insetAmount)
        let topY = rect.minY + insetAmount
        let botY = rect.maxY - insetAmount
        let corner = min(6.0, botHalf * 0.15)

        var path = Path()
        path.move(to: CGPoint(x: cx - topHalf, y: topY))
        path.addLine(to: CGPoint(x: cx + topHalf, y: topY))
        path.addLine(to: CGPoint(x: cx + botHalf, y: botY - corner))
        path.addQuadCurve(
            to: CGPoint(x: cx + botHalf - corner, y: botY),
            control: CGPoint(x: cx + botHalf, y: botY)
        )
        path.addLine(to: CGPoint(x: cx - botHalf + corner, y: botY))
        path.addQuadCurve(
            to: CGPoint(x: cx - botHalf, y: botY - corner),
            control: CGPoint(x: cx - botHalf, y: botY)
        )
        path.closeSubpath()
        return path
    }
}

private struct TaperedBaseShape: Shape {
    let topWidth: CGFloat
    let bottomWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        var path = Path()
        path.move(to: CGPoint(x: cx - topWidth / 2, y: rect.minY))
        path.addLine(to: CGPoint(x: cx + topWidth / 2, y: rect.minY))
        path.addLine(to: CGPoint(x: cx + bottomWidth / 2, y: rect.maxY))
        path.addLine(to: CGPoint(x: cx - bottomWidth / 2, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct SpecularHighlightShape: Shape {
    let topWidth: CGFloat
    let bottomWidth: CGFloat
    let glassHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let topLeftX = cx - topWidth / 2 + topWidth * 0.14
        let botLeftX = cx - bottomWidth / 2 + bottomWidth * 0.16
        let stripeW = topWidth * 0.09
        let topY = rect.minY + glassHeight * 0.08
        let botY = rect.maxY - glassHeight * 0.10

        var path = Path()
        path.move(to: CGPoint(x: topLeftX, y: topY))
        path.addLine(to: CGPoint(x: topLeftX + stripeW, y: topY))
        path.addLine(to: CGPoint(x: botLeftX + stripeW * 0.85, y: botY))
        path.addLine(to: CGPoint(x: botLeftX, y: botY))
        path.closeSubpath()
        return path
    }
}

private struct WaterWaveFillShape: Shape {
    let phaseOffset: CGFloat
    let amplitude: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let steps = 28
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + t * rect.width
            let y = rect.minY + sin(t * .pi * 2 + phaseOffset) * amplitude + amplitude
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
