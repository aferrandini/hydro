import Foundation
#if canImport(AppIntents)
import AppIntents

/// Exposes Hydro's primary App Shortcuts to Siri & the Shortcuts app in English and Spanish
/// via `AppShortcuts.strings` phrase tables.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct HydroShortcutsProvider: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor {
        .navy
    }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: Log250MlIntent(),
            phrases: [
                "Log a glass of water in \(.applicationName)",
                "Add 250 ml of water in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Log Glass (250 ml)"),
            systemImageName: "drop.fill"
        )

        AppShortcut(
            intent: Log500MlIntent(),
            phrases: [
                "Log a bottle of water in \(.applicationName)",
                "Add 500 ml of water in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Log Bottle (500 ml)"),
            systemImageName: "waterbottle.fill"
        )

        AppShortcut(
            intent: LogCustomWaterIntent(),
            phrases: [
                "Log custom water in \(.applicationName)",
                "Add water amount in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Log Custom Water"),
            systemImageName: "slider.horizontal.3"
        )

        AppShortcut(
            intent: GetHydrationProgressIntent(),
            phrases: [
                "Check my hydration progress in \(.applicationName)",
                "How much water have I drunk in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Hydration Progress"),
            systemImageName: "chart.bar.fill"
        )

        AppShortcut(
            intent: GetRemainingWaterIntent(),
            phrases: [
                "Check remaining water in \(.applicationName)",
                "How much water is left in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("Remaining Water"),
            systemImageName: "drop.circle.fill"
        )
    }
}
#endif
