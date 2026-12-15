import Foundation
import SwiftData
import SwiftUI

/// User-configurable or seeded hydration container preset persisted in SwiftData.
@Model
final class CustomContainer: Identifiable {
    var id: UUID = UUID()
    var name: String = ""
    var amountMl: Double = 250.0
    var icon: String = "drop.fill"
    var colorHex: String = "#007AE6"
    var sortOrder: Int = 0
    var isActive: Bool = true
    var presetKey: String?

    init(
        id: UUID = UUID(),
        name: String,
        amountMl: Double,
        icon: String = "drop.fill",
        colorHex: String = "#007AE6",
        sortOrder: Int = 0,
        isActive: Bool = true,
        presetKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.amountMl = amountMl
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isActive = isActive
        self.presetKey = presetKey
    }
}

extension CustomContainer {
    /// Stable key stored in `WaterLog.containerType` for backward compatibility and cross-device localization.
    var persistenceKey: String {
        if let presetKey, !presetKey.isEmpty {
            return presetKey
        }
        return name
    }

    /// Localized display name (uses `ContainerPreset` localization when backed by a built-in `presetKey`).
    var localizedName: String {
        localizedName(locale: nil)
    }

    /// Returns the localized display name for the requested `Locale`.
    func localizedName(locale: Locale?) -> String {
        if let presetKey,
           let preset = ContainerPreset.allCases.first(where: {
               $0.rawValue.caseInsensitiveCompare(presetKey) == .orderedSame
           }) {
            return preset.localizedName(locale: locale)
        }
        return name
    }

    /// Resolved SwiftUI `Color` from `colorHex`, falling back to Hydro blue.
    var swiftUIColor: Color {
        Color(hydroHex: colorHex) ?? .hydroBlue
    }

    /// Curated SF Symbols available in the container customization picker.
    static let availableIcons: [String] = [
        "drop.fill",
        "waterbottle.fill",
        "flask.fill",
        "mug.fill",
        "cup.and.saucer.fill",
        "takeoutbag.and.cup.and.straw.fill",
        "wineglass.fill",
        "water.waves"
    ]

    /// Curated hex palette options for custom containers.
    static let availableColorHexes: [String] = [
        "#00BADD", // Cyan
        "#007AE6", // Blue
        "#1AC7BF", // Teal
        "#34C759", // Green
        "#5856D6", // Indigo
        "#FF9500"  // Orange
    ]

    /// Default containers seeded idempotently on first launch when no containers exist.
    static func defaultSeedDefinitions() -> [(name: String, presetKey: String, amountMl: Double, icon: String, colorHex: String, sortOrder: Int)] {
        [
            ("Glass", ContainerPreset.glass.rawValue, 250.0, "drop.fill", "#00BADD", 0),
            ("Bottle", ContainerPreset.bottle.rawValue, 500.0, "waterbottle.fill", "#007AE6", 1),
            ("Flask", ContainerPreset.flask.rawValue, 750.0, "flask.fill", "#1AC7BF", 2),
            ("Mug", ContainerPreset.mug.rawValue, 350.0, "mug.fill", "#34C759", 3)
        ]
    }
}
