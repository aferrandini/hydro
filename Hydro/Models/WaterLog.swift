import Foundation
import SwiftData
import SwiftUI

/// Represents a single recorded water intake event (`HydroSchemaV2`).
@Model
final class WaterLog: Identifiable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var amountMl: Double = 0.0
    var containerType: String = "Glass"

    // Hydro 2.0 Phase 1 fields (all defaulted/optional for lightweight V1 -> V2 & CloudKit compatibility)
    var source: String = "ios_app"
    var updatedAt: Date?
    var containerID: UUID?
    var containerIconOverride: String?
    var containerColorHex: String?

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        amountMl: Double,
        containerType: String = "Glass",
        source: String = IntakeSource.iosApp.rawValue,
        updatedAt: Date? = nil,
        containerID: UUID? = nil,
        containerIconOverride: String? = nil,
        containerColorHex: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.amountMl = amountMl
        self.containerType = containerType
        self.source = source
        self.updatedAt = updatedAt
        self.containerID = containerID
        self.containerIconOverride = containerIconOverride
        self.containerColorHex = containerColorHex
    }
}

// MARK: - Helper Extensions & Presets

extension WaterLog {
    /// Computes the total water intake logged today across the given entries.
    static func totalIntakeToday(in logs: [WaterLog], calendar: Calendar = .current) -> Double {
        HydrationCalculator.totalIntake(in: logs, on: .now, calendar: calendar)
    }

    /// Typed `IntakeSource` resolved from `source`.
    var intakeSource: IntakeSource {
        IntakeSource(rawValue: source) ?? .unknown
    }

    /// Formatted volume display string (e.g. "250 ml" or "1.5 L").
    var formattedAmount: String {
        if amountMl >= 1000 {
            let liters = amountMl / 1000.0
            if liters.truncatingRemainder(dividingBy: 1) == 0 {
                return String(format: "%.0f L", liters)
            } else {
                return String(format: "%.1f L", liters)
            }
        } else {
            return String(format: "%.0f ml", amountMl)
        }
    }

    /// Formatted volume respecting the user's selected unit preference (`ml` / `L` / `fl oz`).
    func formattedAmount(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> String {
        HydrationVolumeFormatter.format(amountMl: amountMl, preference: preference, locale: locale)
    }

    /// System symbol name corresponding to container type (preferring custom container override if set).
    var containerIcon: String {
        if let containerIconOverride, !containerIconOverride.isEmpty {
            return containerIconOverride
        }
        switch containerType.lowercased() {
        case "glass":
            return "drop.fill"
        case "bottle":
            return "waterbottle.fill"
        case "flask":
            return "flask.fill"
        case "mug":
            return "mug.fill"
        case "tumbler":
            return "cup.and.saucer.fill"
        default:
            return "water.waves"
        }
    }

    /// Resolved SwiftUI tint color for this entry's container.
    var containerColor: Color {
        if let containerColorHex, let color = Color(hydroHex: containerColorHex) {
            return color
        }
        return .hydroBlue
    }

    /// Localized display name for `containerType`, preserving stable English persistence keys.
    var localizedContainerName: String {
        localizedContainerName(locale: nil)
    }

    /// Returns the localized display name for `containerType` in the specified `Locale`.
    func localizedContainerName(locale: Locale?) -> String {
        if let preset = ContainerPreset.allCases.first(where: {
            $0.rawValue.caseInsensitiveCompare(containerType) == .orderedSame
        }) {
            return preset.localizedName(locale: locale)
        }
        return L10n.dynamic(containerType, locale: locale)
    }
}

/// Predefined standard containers for quick selection and localization compatibility.
enum ContainerPreset: String, CaseIterable, Identifiable {
    case glass = "Glass"
    case bottle = "Bottle"
    case flask = "Flask"
    case mug = "Mug"
    case tumbler = "Tumbler"
    case custom = "Custom"

    var id: String { rawValue }

    /// Localized display name for the container preset.
    var localizedName: String {
        localizedName(locale: nil)
    }

    /// Returns the localized container preset name for a specific `Locale`.
    func localizedName(locale: Locale?) -> String {
        switch self {
        case .glass:
            return L10n.string("Glass", locale: locale)
        case .bottle:
            return L10n.string("Bottle", locale: locale)
        case .flask:
            return L10n.string("Flask", locale: locale)
        case .mug:
            return L10n.string("Mug", locale: locale)
        case .tumbler:
            return L10n.string("Tumbler", locale: locale)
        case .custom:
            return L10n.string("Custom", locale: locale)
        }
    }

    var defaultAmountMl: Double {
        switch self {
        case .glass:
            return 250.0
        case .bottle:
            return 500.0
        case .flask:
            return 750.0
        case .mug:
            return 350.0
        case .tumbler:
            return 400.0
        case .custom:
            return 250.0
        }
    }

    var icon: String {
        switch self {
        case .glass:
            return "drop.fill"
        case .bottle:
            return "waterbottle.fill"
        case .flask:
            return "flask.fill"
        case .mug:
            return "mug.fill"
        case .tumbler:
            return "cup.and.saucer.fill"
        case .custom:
            return "slider.horizontal.3"
        }
    }
}
