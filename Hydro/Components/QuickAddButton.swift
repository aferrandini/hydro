import SwiftUI

/// Reusable quick-action button for logging standard or custom container water amounts in one tap.
struct QuickAddButton: View {
    let amountMl: Double
    let label: String
    let iconName: String
    var tintColor: Color = .hydroBlue
    let action: () -> Void

    @State private var tapTrigger = 0
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 44

    var body: some View {
        Button {
            tapTrigger += 1
            action()
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(tintColor.opacity(0.14))
                        .frame(width: min(badgeSize, 56), height: min(badgeSize, 56))

                    Image(systemName: iconName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(tintColor)
                }

                VStack(spacing: 2) {
                    Text("+\(Int(amountMl))")
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(L10n.string("ml"))
                        .font(.caption2.weight(.medium))
                        .fontDesign(.rounded)
                        .foregroundStyle(.secondary)

                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.secondaryAppBackground)
                    .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(tintColor.opacity(0.14), lineWidth: 1)
            )
        }
        .buttonStyle(BouncyButtonStyle())
        .sensoryFeedback(.impact(weight: .light, intensity: 0.8), trigger: tapTrigger)
        .accessibilityLabel(L10n.string("Add \(Int(amountMl)) milliliters, \(label)"))
        .accessibilityHint(L10n.string("Double tap to log this intake"))
    }
}

/// Custom bouncy button style for tactile tap responsiveness.
struct BouncyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

#Preview {
    HStack(spacing: 12) {
        QuickAddButton(amountMl: 250, label: ContainerPreset.glass.localizedName, iconName: "drop.fill", action: {})
        QuickAddButton(amountMl: 500, label: ContainerPreset.bottle.localizedName, iconName: "waterbottle.fill", action: {})
        QuickAddButton(amountMl: 750, label: ContainerPreset.flask.localizedName, iconName: "flask.fill", action: {})
    }
    .padding()
}
