import Foundation

/// User-selected hydration volume unit preference persisted in shared App Group defaults.
enum VolumeUnitPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic
    case metric
    case milliliters
    case fluidOuncesUS

    var id: String { rawValue }

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .automatic:
            return L10n.string("Auto (System)", locale: locale)
        case .metric:
            return L10n.string("Metric (ml / L)", locale: locale)
        case .milliliters:
            return L10n.string("Milliliters (ml)", locale: locale)
        case .fluidOuncesUS:
            return L10n.string("Fluid Ounces (fl oz)", locale: locale)
        }
    }
}

/// Concrete volume display unit resolved from `VolumeUnitPreference` and `Locale`.
enum VolumeDisplayUnit: String, Codable, Equatable, Sendable {
    case metric
    case milliliters
    case fluidOuncesUS
}

/// Input unit used for sliders, Digital Crown, quick-deltas, and Siri intake parameters.
enum IntakeInputUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case milliliters
    case fluidOuncesUS

    var id: String { rawValue }

    var unitSymbol: String {
        switch self {
        case .milliliters:
            return "ml"
        case .fluidOuncesUS:
            return "fl oz"
        }
    }

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .milliliters:
            return L10n.string("Milliliters (ml)", locale: locale)
        case .fluidOuncesUS:
            return L10n.string("Fluid Ounces (fl oz)", locale: locale)
        }
    }
}

/// Pure, stateless formatter and US fluid ounce <-> milliliter converter.
/// All persisted and synced volumes remain canonically in milliliters (`ml`).
enum HydrationVolumeFormatter {
    static let mlPerUSFluidOunce: Double = 29.5735295625

    struct DisplayParts: Equatable, Sendable {
        let valueText: String
        let unitText: String

        var combined: String {
            "\(valueText) \(unitText)"
        }
    }

    struct InputBounds: Equatable, Sendable {
        let range: ClosedRange<Double>
        let step: Double
        let unitLabel: String
    }

    // MARK: - Unit Conversion & Resolution

    static func ml(fromFluidOunces oz: Double) -> Double {
        guard oz.isFinite else { return 0.0 }
        return oz * mlPerUSFluidOunce
    }

    static func fluidOunces(fromMl ml: Double) -> Double {
        guard ml.isFinite else { return 0.0 }
        return ml / mlPerUSFluidOunce
    }

    static func resolveDisplayUnit(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> VolumeDisplayUnit {
        switch preference {
        case .automatic:
            return locale.measurementSystem == .us ? .fluidOuncesUS : .metric
        case .metric:
            return .metric
        case .milliliters:
            return .milliliters
        case .fluidOuncesUS:
            return .fluidOuncesUS
        }
    }

    static func resolveInputUnit(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> IntakeInputUnit {
        switch resolveDisplayUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            return .fluidOuncesUS
        case .metric, .milliliters:
            return .milliliters
        }
    }

    // MARK: - Display Formatting

    static func displayParts(
        amountMl: Double,
        preference: VolumeUnitPreference = .automatic,
        locale: Locale = .current,
        signed: Bool = false,
        compact: Bool = false
    ) -> DisplayParts {
        let safeMl = amountMl.isFinite ? amountMl : 0.0
        let signPrefix: String
        if safeMl < 0 {
            signPrefix = "-"
        } else if signed && safeMl > 0 {
            signPrefix = "+"
        } else {
            signPrefix = ""
        }

        let absMl = abs(safeMl)
        switch resolveDisplayUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            let oz = fluidOunces(fromMl: absMl)
            let numberText = formatFluidOunceNumber(oz, compact: compact)
            return DisplayParts(valueText: signPrefix + numberText, unitText: "fl oz")

        case .metric:
            if absMl >= 1000.0 {
                let liters = absMl / 1000.0
                let numberText = formatMetricLiterNumber(liters)
                return DisplayParts(valueText: signPrefix + numberText, unitText: "L")
            }
            return DisplayParts(valueText: signPrefix + "\(Int(absMl.rounded()))", unitText: "ml")

        case .milliliters:
            return DisplayParts(valueText: signPrefix + "\(Int(absMl.rounded()))", unitText: "ml")
        }
    }

    static func format(
        amountMl: Double,
        preference: VolumeUnitPreference = .automatic,
        locale: Locale = .current,
        signed: Bool = false,
        compact: Bool = false
    ) -> String {
        displayParts(
            amountMl: amountMl,
            preference: preference,
            locale: locale,
            signed: signed,
            compact: compact
        ).combined
    }

    /// Formats a `current / target` pair compactly, reusing a shared unit suffix when both values share the same unit.
    static func formatPair(
        currentMl: Double,
        targetMl: Double,
        preference: VolumeUnitPreference = .automatic,
        locale: Locale = .current
    ) -> String {
        let currentParts = displayParts(amountMl: currentMl, preference: preference, locale: locale)
        let targetParts = displayParts(amountMl: targetMl, preference: preference, locale: locale)
        if currentParts.unitText == targetParts.unitText {
            return "\(currentParts.valueText) / \(targetParts.valueText) \(targetParts.unitText)"
        }
        return "\(currentParts.combined) / \(targetParts.combined)"
    }

    /// Formats a spoken/VoiceOver volume phrase in the active unit and requested `Locale`.
    static func accessibleVolume(
        amountMl: Double,
        preference: VolumeUnitPreference = .automatic,
        locale: Locale? = nil
    ) -> String {
        let resolvedLocale = locale ?? .current
        let parts = displayParts(amountMl: amountMl, preference: preference, locale: resolvedLocale)
        switch parts.unitText {
        case "fl oz":
            return L10n.string("\(parts.valueText) fluid ounces", locale: locale)
        case "L":
            return L10n.string("\(parts.valueText) liters", locale: locale)
        default:
            return L10n.string("\(parts.valueText) milliliters", locale: locale)
        }
    }

    // MARK: - Natural Input Bounds, Presets & Conversion

    static func intakeInputBounds(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> InputBounds {
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            return InputBounds(range: 2.0...100.0, step: 0.5, unitLabel: "fl oz")
        case .milliliters:
            return InputBounds(
                range: 50.0...HydrationCalculator.maxCustomSliderMl,
                step: 25.0,
                unitLabel: "ml"
            )
        }
    }

    static func intakeDeltaPresets(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> [Double] {
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            return [-4.0, -2.0, 2.0, 4.0, 8.0]
        case .milliliters:
            return [-100.0, -50.0, 50.0, 100.0, 250.0]
        }
    }

    static func dailyGoalInputBounds(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> InputBounds {
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            return InputBounds(range: 17.0...169.0, step: 1.0, unitLabel: "fl oz")
        case .milliliters:
            return InputBounds(
                range: HydrationCalculator.minDailyGoalMl...HydrationCalculator.maxDailyGoalMl,
                step: 50.0,
                unitLabel: "ml"
            )
        }
    }

    static func dailyGoalPresetsMl(
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> [Double] {
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            return [50.0, 64.0, 80.0, 100.0].map { oz in
                let converted = ml(fromFluidOunces: oz).rounded()
                return min(HydrationCalculator.maxDailyGoalMl, max(HydrationCalculator.minDailyGoalMl, converted))
            }
        case .milliliters:
            return [1500.0, 2000.0, 2500.0, 3000.0]
        }
    }

    static func intakeInputValue(
        fromMl ml: Double,
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> Double {
        let bounds = intakeInputBounds(preference: preference, locale: locale)
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            let rawOz = fluidOunces(fromMl: ml)
            let snapped = (rawOz / bounds.step).rounded() * bounds.step
            return min(max(snapped, bounds.range.lowerBound), bounds.range.upperBound)
        case .milliliters:
            return min(max(ml.rounded(), bounds.range.lowerBound), bounds.range.upperBound)
        }
    }

    static func ml(
        fromIntakeInput value: Double,
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> Double {
        let rawMl: Double
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            rawMl = (ml(fromFluidOunces: value) * 10.0).rounded() / 10.0
        case .milliliters:
            rawMl = value.rounded()
        }
        return min(max(rawMl, HydrationCalculator.minIntakeMl), HydrationCalculator.maxSingleIntakeMl)
    }

    static func dailyGoalInputValue(
        fromMl ml: Double,
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> Double {
        let bounds = dailyGoalInputBounds(preference: preference, locale: locale)
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            let snapped = fluidOunces(fromMl: ml).rounded()
            return min(max(snapped, bounds.range.lowerBound), bounds.range.upperBound)
        case .milliliters:
            let snapped = (ml / bounds.step).rounded() * bounds.step
            return min(max(snapped, bounds.range.lowerBound), bounds.range.upperBound)
        }
    }

    static func dailyGoalMl(
        fromInputValue value: Double,
        preference: VolumeUnitPreference,
        locale: Locale = .current
    ) -> Double {
        let rawMl: Double
        switch resolveInputUnit(preference: preference, locale: locale) {
        case .fluidOuncesUS:
            rawMl = ml(fromFluidOunces: value).rounded()
        case .milliliters:
            rawMl = value.rounded()
        }
        return min(max(rawMl, HydrationCalculator.minDailyGoalMl), HydrationCalculator.maxDailyGoalMl)
    }

    static func formatInputNumber(_ value: Double, inputUnit: IntakeInputUnit) -> String {
        switch inputUnit {
        case .fluidOuncesUS:
            return formatFluidOunceNumber(value, compact: false)
        case .milliliters:
            return "\(Int(value.rounded()))"
        }
    }

    static func formatSignedDelta(_ delta: Double, inputUnit: IntakeInputUnit) -> String {
        let prefix = delta > 0 ? "+" : (delta < 0 ? "-" : "")
        let mag = abs(delta)
        switch inputUnit {
        case .fluidOuncesUS:
            return prefix + formatFluidOunceNumber(mag, compact: false)
        case .milliliters:
            return prefix + "\(Int(mag.rounded()))"
        }
    }

    // MARK: - Private Formatting Helpers

    private static func formatFluidOunceNumber(_ oz: Double, compact: Bool) -> String {
        let roundedTenth = (oz * 10.0).rounded() / 10.0
        if compact && roundedTenth >= 100.0 {
            return "\(Int(roundedTenth.rounded()))"
        }
        if abs(roundedTenth - roundedTenth.rounded()) < 0.05 {
            return "\(Int(roundedTenth.rounded()))"
        }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), roundedTenth)
    }

    private static func formatMetricLiterNumber(_ liters: Double) -> String {
        let roundedTenth = (liters * 10.0).rounded() / 10.0
        if abs(roundedTenth - roundedTenth.rounded()) < 0.05 {
            return "\(Int(roundedTenth.rounded()))"
        }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), roundedTenth)
    }
}
