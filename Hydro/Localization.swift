import Foundation

/// Resolves the appropriate resource bundle for both Xcode app targets and Swift Package Manager tests.
enum HydroBundle {
    static var current: Bundle {
        #if SWIFT_PACKAGE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }
}

/// Centralized localization lookup helper targeting `HydroBundle.current`.
enum L10n {
    /// Looks up a localized string for a static localization key/value in `HydroBundle.current`.
    /// When `locale` is `nil` (default), uses the app/system preferred localization automatically.
    /// Pass an explicit `Locale` (e.g., `Locale(identifier: "es")`) in tests or previews to target a specific language.
    static func string(
        _ key: String.LocalizationValue,
        locale: Locale? = nil
    ) -> String {
        if let locale, let overrideBundle = localizedBundle(for: locale) {
            return String(localized: key, bundle: overrideBundle, locale: locale)
        }
        return String(localized: key, bundle: HydroBundle.current, locale: locale ?? .current)
    }

    /// Looks up a dynamic runtime string key (such as persisted `WaterLog.containerType`).
    static func dynamic(
        _ key: String,
        locale: Locale? = nil
    ) -> String {
        let targetBundle = locale.flatMap { localizedBundle(for: $0) } ?? HydroBundle.current
        return targetBundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// Resolves a language-specific `.lproj` sub-bundle within `HydroBundle.current`, if available.
    static func localizedBundle(for locale: Locale) -> Bundle? {
        let baseBundle = HydroBundle.current
        let languageCode = locale.language.languageCode?.identifier
        let candidates = [locale.identifier, languageCode].compactMap { $0 }
        for candidate in candidates {
            if let path = baseBundle.path(forResource: candidate, ofType: "lproj"),
               let bundle = Bundle(path: path) {
                return bundle
            }
        }
        return nil
    }
}
