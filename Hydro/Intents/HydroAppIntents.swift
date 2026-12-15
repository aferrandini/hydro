import Foundation
import SwiftData
#if canImport(AppIntents)
import AppIntents

/// AppEnum exposing Hydro's built-in container presets to Siri & Shortcuts parameters.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
enum ContainerPresetAppEnum: String, AppEnum {
    case glass = "Glass"
    case bottle = "Bottle"
    case flask = "Flask"
    case mug = "Mug"
    case tumbler = "Tumbler"
    case custom = "Custom"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("Container"))
    }

    static var caseDisplayRepresentations: [ContainerPresetAppEnum: DisplayRepresentation] {
        [
            .glass: DisplayRepresentation(title: LocalizedStringResource("Glass")),
            .bottle: DisplayRepresentation(title: LocalizedStringResource("Bottle")),
            .flask: DisplayRepresentation(title: LocalizedStringResource("Flask")),
            .mug: DisplayRepresentation(title: LocalizedStringResource("Mug")),
            .tumbler: DisplayRepresentation(title: LocalizedStringResource("Tumbler")),
            .custom: DisplayRepresentation(title: LocalizedStringResource("Custom"))
        ]
    }

    var containerPreset: ContainerPreset {
        ContainerPreset(rawValue: rawValue) ?? .custom
    }
}

/// AppEnum exposing supported input volume units (`ml` or US `fl oz`) to Siri & Shortcuts parameters.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
enum VolumeInputUnitAppEnum: String, AppEnum {
    case milliliters = "ml"
    case fluidOuncesUS = "fl oz"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: LocalizedStringResource("Unit"))
    }

    static var caseDisplayRepresentations: [VolumeInputUnitAppEnum: DisplayRepresentation] {
        [
            .milliliters: DisplayRepresentation(title: LocalizedStringResource("Milliliters (ml)")),
            .fluidOuncesUS: DisplayRepresentation(title: LocalizedStringResource("Fluid Ounces (fl oz)"))
        ]
    }

    var inputUnit: IntakeInputUnit {
        switch self {
        case .milliliters:
            return .milliliters
        case .fluidOuncesUS:
            return .fluidOuncesUS
        }
    }
}

/// Typed user-facing errors thrown by Hydro's App Intents.
enum HydroIntentError: Error, LocalizedError, Equatable {
    case validation(HydrationValidationError)

    var errorDescription: String? {
        switch self {
        case .validation(let error):
            return error.errorDescription
        }
    }
}

/// Shared `@MainActor` execution layer ensuring every Widget action and Siri Intent
/// validates, persists, snapshots, and evaluates pace through `HydrationService`.
@MainActor
enum HydroIntentExecutor {
    struct LogOutcome: Equatable {
        let addedAmountMl: Int
        let containerDisplayName: String
        let snapshot: HydroWidgetSnapshot
    }

    static func makeSharedService(
        defaults: UserDefaults? = nil
    ) -> (container: ModelContainer, service: HydrationService) {
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        HydroWidgetStore.migrateSharedPreferencesIfNeeded(to: resolvedDefaults)
        let (container, _, _) = HydroModelContainerFactory.makeSharedAppContainer()
        let service = makeService(modelContext: container.mainContext, defaults: resolvedDefaults)
        return (container, service)
    }

    static func makeService(
        modelContext: ModelContext,
        defaults: UserDefaults? = nil,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) -> HydrationService {
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        #if HYDRO_WIDGET_EXTENSION
        return HydrationService(
            modelContext: modelContext,
            defaults: resolvedDefaults,
            widgetDefaults: resolvedDefaults,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
        #else
        return HydrationService(
            modelContext: modelContext,
            watchSyncManager: nil,
            defaults: resolvedDefaults,
            widgetDefaults: resolvedDefaults,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
        #endif
    }

    @discardableResult
    static func logWater(
        amount: Double,
        unit: IntakeInputUnit? = nil,
        containerType: String? = nil,
        source: IntakeSource,
        modelContext: ModelContext? = nil,
        defaults: UserDefaults? = nil,
        referenceDate: Date = .now,
        locale: Locale = .current,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) throws -> LogOutcome {
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        let resolvedUnit = unit ?? HydrationVolumeFormatter.resolveInputUnit(
            preference: HydroWidgetStore.preferredVolumeUnit(userDefaults: resolvedDefaults),
            locale: locale
        )
        let amountMl: Double
        switch resolvedUnit {
        case .fluidOuncesUS:
            if amount.isFinite {
                amountMl = (HydrationVolumeFormatter.ml(fromFluidOunces: amount) * 10.0).rounded() / 10.0
            } else {
                amountMl = amount
            }
        case .milliliters:
            amountMl = amount
        }
        return try logWater(
            amountMl: amountMl,
            containerType: containerType,
            source: source,
            modelContext: modelContext,
            defaults: resolvedDefaults,
            referenceDate: referenceDate,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
    }

    @discardableResult
    static func logWater(
        amountMl: Double,
        containerType: String? = nil,
        source: IntakeSource,
        modelContext: ModelContext? = nil,
        defaults: UserDefaults? = nil,
        referenceDate: Date = .now,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) throws -> LogOutcome {
        let retainedContainer: ModelContainer?
        let service: HydrationService
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()

        if let modelContext {
            retainedContainer = nil
            service = makeService(
                modelContext: modelContext,
                defaults: resolvedDefaults,
                reloadWidgetsHandler: reloadWidgetsHandler
            )
        } else {
            let built = makeSharedService(defaults: resolvedDefaults)
            retainedContainer = built.container
            service = built.service
        }
        defer { _ = retainedContainer }

        let resolvedType = containerType ?? defaultContainerType(for: amountMl)
        let matchingContainer = service.fetchContainers(activeOnly: false).first {
            $0.persistenceKey.caseInsensitiveCompare(resolvedType) == .orderedSame
                || $0.name.caseInsensitiveCompare(resolvedType) == .orderedSame
        }

        let log: WaterLog
        do {
            log = try service.addLog(
                amountMl: amountMl,
                containerType: resolvedType,
                timestamp: referenceDate,
                source: source,
                container: matchingContainer
            )
        } catch let validationError as HydrationValidationError {
            throw HydroIntentError.validation(validationError)
        }

        let snapshot = service.buildWidgetSnapshot(
            dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: resolvedDefaults),
            referenceDate: referenceDate
        )
        return LogOutcome(
            addedAmountMl: Int(log.amountMl.rounded()),
            containerDisplayName: matchingContainer?.localizedName ?? log.localizedContainerName,
            snapshot: snapshot
        )
    }

    static func currentProgressSnapshot(
        modelContext: ModelContext? = nil,
        defaults: UserDefaults? = nil,
        referenceDate: Date = .now
    ) -> HydroWidgetSnapshot {
        let retainedContainer: ModelContainer?
        let service: HydrationService
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()

        if let modelContext {
            retainedContainer = nil
            service = makeService(modelContext: modelContext, defaults: resolvedDefaults)
        } else {
            let built = makeSharedService(defaults: resolvedDefaults)
            retainedContainer = built.container
            service = built.service
        }
        defer { _ = retainedContainer }

        return service.buildWidgetSnapshot(
            dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: resolvedDefaults),
            referenceDate: referenceDate
        )
    }

    static func progressSummaryMessage(
        for snapshot: HydroWidgetSnapshot,
        preference: VolumeUnitPreference? = nil,
        locale: Locale? = nil
    ) -> String {
        let resolvedPreference = preference ?? HydroWidgetStore.preferredVolumeUnit()
        let resolvedLocale = locale ?? .current
        let displayUnit = HydrationVolumeFormatter.resolveDisplayUnit(
            preference: resolvedPreference,
            locale: resolvedLocale
        )
        let percent = snapshot.percentage(referenceDate: snapshot.updatedAt)

        if displayUnit == .fluidOuncesUS {
            let totalText = HydrationVolumeFormatter.format(
                amountMl: snapshot.effectiveTotalMl(referenceDate: snapshot.updatedAt),
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            let goalText = HydrationVolumeFormatter.format(
                amountMl: snapshot.dailyGoalMl,
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            if let pace = snapshot.paceStatus {
                let paceTitle = pace.localizedTitle(locale: locale)
                return L10n.string("You've logged \(totalText) of \(goalText) today (\(percent)%). Pace: \(paceTitle).", locale: locale)
            }
            return L10n.string("You've logged \(totalText) of \(goalText) today (\(percent)%).", locale: locale)
        }

        let total = Int(snapshot.effectiveTotalMl(referenceDate: snapshot.updatedAt).rounded())
        let goal = Int(snapshot.dailyGoalMl.rounded())
        if let pace = snapshot.paceStatus {
            let paceTitle = pace.localizedTitle(locale: locale)
            return L10n.string("You've logged \(total) of \(goal) ml today (\(percent)%). Pace: \(paceTitle).", locale: locale)
        }
        return L10n.string("You've logged \(total) of \(goal) ml today (\(percent)%).", locale: locale)
    }

    static func remainingSummaryMessage(
        for snapshot: HydroWidgetSnapshot,
        preference: VolumeUnitPreference? = nil,
        locale: Locale? = nil
    ) -> String {
        let resolvedPreference = preference ?? HydroWidgetStore.preferredVolumeUnit()
        let resolvedLocale = locale ?? .current
        let displayUnit = HydrationVolumeFormatter.resolveDisplayUnit(
            preference: resolvedPreference,
            locale: resolvedLocale
        )

        if displayUnit == .fluidOuncesUS {
            let totalText = HydrationVolumeFormatter.format(
                amountMl: snapshot.effectiveTotalMl(referenceDate: snapshot.updatedAt),
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            if snapshot.isGoalReached(referenceDate: snapshot.updatedAt) {
                return L10n.string("You've already reached your daily goal with \(totalText) logged today.", locale: locale)
            }
            let remainingText = HydrationVolumeFormatter.format(
                amountMl: snapshot.remainingMl(referenceDate: snapshot.updatedAt),
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            let goalText = HydrationVolumeFormatter.format(
                amountMl: snapshot.dailyGoalMl,
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            return L10n.string("You have \(remainingText) left to reach your \(goalText) daily goal.", locale: locale)
        }

        let total = Int(snapshot.effectiveTotalMl(referenceDate: snapshot.updatedAt).rounded())
        if snapshot.isGoalReached(referenceDate: snapshot.updatedAt) {
            return L10n.string("You've already reached your daily goal with \(total) ml logged today.", locale: locale)
        }
        let remaining = Int(snapshot.remainingMl(referenceDate: snapshot.updatedAt).rounded())
        let goal = Int(snapshot.dailyGoalMl.rounded())
        return L10n.string("You have \(remaining) ml left to reach your \(goal) ml daily goal.", locale: locale)
    }

    static func loggedConfirmationMessage(
        for outcome: LogOutcome,
        preference: VolumeUnitPreference? = nil,
        locale: Locale? = nil
    ) -> String {
        let resolvedPreference = preference ?? HydroWidgetStore.preferredVolumeUnit()
        let resolvedLocale = locale ?? .current
        let displayUnit = HydrationVolumeFormatter.resolveDisplayUnit(
            preference: resolvedPreference,
            locale: resolvedLocale
        )
        let percent = outcome.snapshot.percentage(referenceDate: outcome.snapshot.updatedAt)

        if displayUnit == .fluidOuncesUS {
            let addedText = HydrationVolumeFormatter.format(
                amountMl: Double(outcome.addedAmountMl),
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            let totalText = HydrationVolumeFormatter.format(
                amountMl: outcome.snapshot.effectiveTotalMl(referenceDate: outcome.snapshot.updatedAt),
                preference: .fluidOuncesUS,
                locale: resolvedLocale
            )
            return L10n.string("Logged \(addedText) (\(outcome.containerDisplayName)). Today: \(totalText) (\(percent)%).", locale: locale)
        }

        let total = Int(outcome.snapshot.effectiveTotalMl(referenceDate: outcome.snapshot.updatedAt).rounded())
        return L10n.string("Logged \(outcome.addedAmountMl) ml (\(outcome.containerDisplayName)). Today: \(total) ml (\(percent)%).", locale: locale)
    }

    private static func defaultContainerType(for amountMl: Double) -> String {
        let rounded = Int(amountMl.rounded())
        switch rounded {
        case 250:
            return ContainerPreset.glass.rawValue
        case 350:
            return ContainerPreset.mug.rawValue
        case 500:
            return ContainerPreset.bottle.rawValue
        case 750:
            return ContainerPreset.flask.rawValue
        default:
            return ContainerPreset.custom.rawValue
        }
    }
}

// MARK: - Interactive Widget & Siri AppIntents

/// Parameterized interactive widget quick-add intent backed by `HydrationService`.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct LogWaterAmountIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log Water")
    static let description = IntentDescription(LocalizedStringResource("Adds a quick hydration entry from your Home Screen widget."))
    static let openAppWhenRun: Bool = false

    @Parameter(title: LocalizedStringResource("Amount (ml)"))
    var amountMl: Double

    @Parameter(title: LocalizedStringResource("Container"))
    var containerType: String

    init() {
        self.amountMl = 250
        self.containerType = ContainerPreset.glass.rawValue
    }

    init(amountMl: Double, containerType: String? = nil) {
        self.amountMl = amountMl
        switch Int(amountMl.rounded()) {
        case 250:
            self.containerType = containerType ?? ContainerPreset.glass.rawValue
        case 500:
            self.containerType = containerType ?? ContainerPreset.bottle.rawValue
        case 750:
            self.containerType = containerType ?? ContainerPreset.flask.rawValue
        default:
            self.containerType = containerType ?? ContainerPreset.custom.rawValue
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try HydroIntentExecutor.logWater(
            amountMl: amountMl,
            containerType: containerType,
            source: .widget
        )
        return .result()
    }
}

/// Logs a standard 250 ml glass via Siri or Shortcuts.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct Log250MlIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log Glass (250 ml)")
    static let description = IntentDescription(LocalizedStringResource("Logs a 250 ml glass of water in Hydro."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try HydroIntentExecutor.logWater(
            amountMl: 250,
            containerType: ContainerPreset.glass.rawValue,
            source: .siri
        )
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.loggedConfirmationMessage(for: outcome)))
    }
}

/// Logs a standard 500 ml bottle via Siri or Shortcuts.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct Log500MlIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log Bottle (500 ml)")
    static let description = IntentDescription(LocalizedStringResource("Logs a 500 ml bottle of water in Hydro."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try HydroIntentExecutor.logWater(
            amountMl: 500,
            containerType: ContainerPreset.bottle.rawValue,
            source: .siri
        )
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.loggedConfirmationMessage(for: outcome)))
    }
}

/// Logs a standard 750 ml flask via Siri or Shortcuts.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct Log750MlIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log Flask (750 ml)")
    static let description = IntentDescription(LocalizedStringResource("Logs a 750 ml flask of water in Hydro."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try HydroIntentExecutor.logWater(
            amountMl: 750,
            containerType: ContainerPreset.flask.rawValue,
            source: .siri
        )
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.loggedConfirmationMessage(for: outcome)))
    }
}

/// Logs a user-specified amount of water in milliliters or US fluid ounces via Siri or Shortcuts.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct LogCustomWaterIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Log Custom Water")
    static let description = IntentDescription(LocalizedStringResource("Logs a custom water amount in Hydro."))
    static let openAppWhenRun: Bool = false

    @Parameter(
        title: LocalizedStringResource("Amount"),
        requestValueDialog: IntentDialog(LocalizedStringResource("How much water did you drink?"))
    )
    var amountMl: Double

    @Parameter(title: LocalizedStringResource("Unit"))
    var unit: VolumeInputUnitAppEnum?

    @Parameter(title: LocalizedStringResource("Container"), default: .custom)
    var container: ContainerPresetAppEnum

    init() {
        self.amountMl = 250
        self.unit = nil
        self.container = .custom
    }

    init(
        amountMl: Double,
        container: ContainerPresetAppEnum = .custom,
        unit: VolumeInputUnitAppEnum? = nil
    ) {
        self.amountMl = amountMl
        self.container = container
        self.unit = unit
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try HydroIntentExecutor.logWater(
            amount: amountMl,
            unit: unit?.inputUnit,
            containerType: container.containerPreset.rawValue,
            source: .siri
        )
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.loggedConfirmationMessage(for: outcome)))
    }
}

/// Reports today's hydration intake, daily target, percentage, and current pace via Siri.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct GetHydrationProgressIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Check Hydration Progress")
    static let description = IntentDescription(LocalizedStringResource("Reports today's water intake, completion percentage, and pace status."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = HydroIntentExecutor.currentProgressSnapshot()
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.progressSummaryMessage(for: snapshot)))
    }
}

/// Reports how many milliliters remain to complete today's daily goal via Siri.
@available(iOS 17.0, macOS 14.0, watchOS 10.0, *)
struct GetRemainingWaterIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("Check Remaining Water")
    static let description = IntentDescription(LocalizedStringResource("Reports how much water remains until your daily hydration goal."))
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = HydroIntentExecutor.currentProgressSnapshot()
        return .result(dialog: IntentDialog(stringLiteral: HydroIntentExecutor.remainingSummaryMessage(for: snapshot)))
    }
}
#endif
