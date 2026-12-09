import SwiftUI

/// Shared brand palette and cross-platform semantic colors for Hydro (iOS, watchOS, WidgetKit, macOS).
extension Color {
    // MARK: - Brand Palette

    static let hydroCyan = Color(red: 0.0, green: 0.73, blue: 0.83)
    static let hydroBlue = Color(red: 0.0, green: 0.48, blue: 0.90)
    static let hydroTeal = Color(red: 0.10, green: 0.78, blue: 0.75)
    static let hydroSuccess = Color(red: 0.20, green: 0.78, blue: 0.35)

    /// Gradient colors for circular progress indicators on iOS and watchOS.
    static func hydroRingColors(isGoalReached: Bool) -> [Color] {
        if isGoalReached {
            return [.green, .mint, .green]
        }
        return [.hydroCyan, .hydroBlue, .hydroTeal]
    }

    // MARK: - Cross-Platform Background Helpers

    static var appBackground: Color {
        #if canImport(UIKit) && !os(watchOS)
        return Color(uiColor: .systemBackground)
        #elseif canImport(AppKit)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color.black
        #endif
    }

    static var secondaryAppBackground: Color {
        #if canImport(UIKit) && !os(watchOS)
        return Color(uiColor: .secondarySystemBackground)
        #elseif canImport(AppKit)
        return Color(nsColor: .controlBackgroundColor)
        #else
        return Color.gray.opacity(0.2)
        #endif
    }

    static var tertiaryAppBackground: Color {
        #if canImport(UIKit) && !os(watchOS)
        return Color(uiColor: .tertiarySystemBackground)
        #elseif canImport(AppKit)
        return Color(nsColor: .underPageBackgroundColor)
        #else
        return Color.gray.opacity(0.14)
        #endif
    }

    static var tertiaryAppFill: Color {
        #if canImport(UIKit) && !os(watchOS)
        return Color(uiColor: .tertiarySystemFill)
        #elseif canImport(AppKit)
        return Color(nsColor: .separatorColor)
        #else
        return Color.gray.opacity(0.25)
        #endif
    }

    // MARK: - Hex Parsing

    /// Initializes a SwiftUI `Color` from a 6-digit `#RRGGBB` or `RRGGBB` hex string.
    init?(hydroHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}
