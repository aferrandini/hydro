import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("Dual Volume Units, Siri Unit Input & Sync Tests")
struct UnitSupportTests {
    private let usEnglish = Locale(identifier: "en_US")
    private let spanish = Locale(identifier: "es_ES")
    private let french = Locale(identifier: "fr_FR")

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.units.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test("Auto preference resolves en_US to fluid ounces and metric locales to metric")
    func automaticLocaleResolution() {
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .automatic, locale: usEnglish) == .fluidOuncesUS)
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .automatic, locale: spanish) == .metric)
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .automatic, locale: french) == .metric)

        #expect(HydrationVolumeFormatter.resolveInputUnit(preference: .automatic, locale: usEnglish) == .fluidOuncesUS)
        #expect(HydrationVolumeFormatter.resolveInputUnit(preference: .automatic, locale: spanish) == .milliliters)

        // Manual overrides ignore device locale
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .metric, locale: usEnglish) == .metric)
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .milliliters, locale: usEnglish) == .milliliters)
        #expect(HydrationVolumeFormatter.resolveDisplayUnit(preference: .fluidOuncesUS, locale: spanish) == .fluidOuncesUS)
    }

    @Test("Exact US fluid ounce conversions round-trip accurately within tolerance")
    func exactConversionMath() {
        let onePintMl = HydrationVolumeFormatter.ml(fromFluidOunces: 16.0)
        #expect(abs(onePintMl - 473.176473) < 0.0001)
        #expect(abs(HydrationVolumeFormatter.fluidOunces(fromMl: onePintMl) - 16.0) < 0.0001)

        #expect(HydrationVolumeFormatter.format(amountMl: 250, preference: .fluidOuncesUS, locale: usEnglish) == "8.5 fl oz")
        #expect(HydrationVolumeFormatter.format(amountMl: 500, preference: .fluidOuncesUS, locale: usEnglish) == "16.9 fl oz")
        #expect(HydrationVolumeFormatter.format(amountMl: 2000, preference: .fluidOuncesUS, locale: usEnglish) == "67.6 fl oz")
        #expect(HydrationVolumeFormatter.format(amountMl: onePintMl, preference: .fluidOuncesUS, locale: usEnglish) == "16 fl oz")

        #expect(HydrationVolumeFormatter.format(amountMl: 250, preference: .metric, locale: spanish) == "250 ml")
        #expect(HydrationVolumeFormatter.format(amountMl: 1000, preference: .metric, locale: spanish) == "1 L")
        #expect(HydrationVolumeFormatter.format(amountMl: 1500, preference: .metric, locale: spanish) == "1.5 L")
        #expect(HydrationVolumeFormatter.format(amountMl: 1500, preference: .milliliters, locale: spanish) == "1500 ml")

        #expect(
            HydrationVolumeFormatter.formatPair(
                currentMl: 250,
                targetMl: 2000,
                preference: .fluidOuncesUS,
                locale: usEnglish
            ) == "8.5 / 67.6 fl oz"
        )
        #expect(
            HydrationVolumeFormatter.format(
                amountMl: 250,
                preference: .fluidOuncesUS,
                locale: usEnglish,
                signed: true,
                compact: true
            ) == "+8.5 fl oz"
        )
    }

    @Test("WaterLog canonical storage remains invariant in ml across unit preference changes")
    func canonicalStorageNoDrift() {
        let log = WaterLog(amountMl: 473.2, containerType: "Bottle")
        #expect(log.amountMl == 473.2)
        #expect(log.formattedAmount == "473 ml")
        #expect(log.formattedAmount(preference: .fluidOuncesUS, locale: usEnglish) == "16 fl oz")
        #expect(log.formattedAmount(preference: .metric, locale: spanish) == "473 ml")

        let literLog = WaterLog(amountMl: 1500, containerType: "Flask")
        #expect(literLog.formattedAmount == "1.5 L")
        #expect(literLog.formattedAmount(preference: .milliliters, locale: spanish) == "1500 ml")
        #expect(literLog.formattedAmount(preference: .fluidOuncesUS, locale: usEnglish) == "50.7 fl oz")
        #expect(literLog.amountMl == 1500)
    }

    @Test("Natural fl oz input bounds, presets, and daily goal clamping respect HydrationCalculator limits")
    func naturalInputBoundsAndPresets() {
        let intakeBoundsOz = HydrationVolumeFormatter.intakeInputBounds(preference: .fluidOuncesUS, locale: usEnglish)
        #expect(intakeBoundsOz.range == 2.0...100.0)
        #expect(intakeBoundsOz.step == 0.5)
        #expect(HydrationVolumeFormatter.intakeDeltaPresets(preference: .fluidOuncesUS, locale: usEnglish) == [-4, -2, 2, 4, 8])

        let goalBoundsOz = HydrationVolumeFormatter.dailyGoalInputBounds(preference: .fluidOuncesUS, locale: usEnglish)
        #expect(goalBoundsOz.range == 17.0...169.0)
        #expect(goalBoundsOz.step == 1.0)

        let presetsMl = HydrationVolumeFormatter.dailyGoalPresetsMl(preference: .fluidOuncesUS, locale: usEnglish)
        #expect(presetsMl.count == 4)
        for goalMl in presetsMl {
            #expect(goalMl >= HydrationCalculator.minDailyGoalMl)
            #expect(goalMl <= HydrationCalculator.maxDailyGoalMl)
        }
        // 64 fl oz ~= 1893 ml
        #expect(abs(presetsMl[1] - 1893.0) <= 1.0)
    }

    @Test("HydroWidgetStore migrates, persists, and reads preferredVolumeUnit")
    func widgetStoreUnitPersistence() throws {
        let (legacyDefaults, legacySuite) = try makeIsolatedDefaults()
        let (sharedDefaults, sharedSuite) = try makeIsolatedDefaults()
        let previousStandard = UserDefaults.standard.object(forKey: HydroWidgetStore.preferredVolumeUnitKey)
        defer {
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            sharedDefaults.removePersistentDomain(forName: sharedSuite)
            if let previousStandard {
                UserDefaults.standard.set(previousStandard, forKey: HydroWidgetStore.preferredVolumeUnitKey)
            } else {
                UserDefaults.standard.removeObject(forKey: HydroWidgetStore.preferredVolumeUnitKey)
            }
        }

        #expect(HydroWidgetStore.sharedPreferenceKeys.contains(HydroWidgetStore.preferredVolumeUnitKey))

        legacyDefaults.set(VolumeUnitPreference.fluidOuncesUS.rawValue, forKey: HydroWidgetStore.preferredVolumeUnitKey)
        HydroWidgetStore.migrateSharedPreferencesIfNeeded(from: legacyDefaults, to: sharedDefaults)
        #expect(HydroWidgetStore.preferredVolumeUnit(userDefaults: sharedDefaults) == .fluidOuncesUS)

        HydroWidgetStore.setPreferredVolumeUnit(.milliliters, userDefaults: sharedDefaults)
        #expect(HydroWidgetStore.preferredVolumeUnit(userDefaults: sharedDefaults) == .milliliters)
    }

    @Test("WatchSyncPayload syncs preferredVolumeUnit via LWW and preserves backward compatibility")
    func watchSyncUnitPreferenceLWWAndBackwardCompatibility() throws {
        let t1 = Date(timeIntervalSince1970: 1_796_600_000)
        let t2 = t1.addingTimeInterval(120)

        let payload = try #require(WatchSyncMerger.buildPayload(
            from: [
                .preferredVolumeUnit(rawValue: VolumeUnitPreference.metric.rawValue, updatedAt: t1),
                .preferredVolumeUnit(rawValue: VolumeUnitPreference.fluidOuncesUS.rawValue, updatedAt: t2)
            ],
            sentAt: t2
        ))
        #expect(payload.preferredVolumeUnit == VolumeUnitPreference.fluidOuncesUS.rawValue)
        #expect(payload.preferredVolumeUnitUpdatedAt == t2)

        // Newer incoming unit overwrites older local unit
        let newerMerge = WatchSyncMerger.merge(
            payload: payload,
            into: [],
            knownDeletedTimestamps: [:],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            currentPreferredVolumeUnit: VolumeUnitPreference.metric.rawValue,
            currentPreferredVolumeUnitUpdatedAt: t1,
            insert: { _ in },
            delete: { _ in }
        )
        #expect(newerMerge.resolvedPreferredVolumeUnit == VolumeUnitPreference.fluidOuncesUS.rawValue)
        #expect(newerMerge.resolvedPreferredVolumeUnitUpdatedAt == t2)

        // Stale incoming unit is ignored when local timestamp is newer
        let staleMerge = WatchSyncMerger.merge(
            payload: payload,
            into: [],
            knownDeletedTimestamps: [:],
            currentGoalMl: 2000,
            currentGoalUpdatedAt: nil,
            currentPreferredVolumeUnit: VolumeUnitPreference.milliliters.rawValue,
            currentPreferredVolumeUnitUpdatedAt: t2.addingTimeInterval(60),
            insert: { _ in },
            delete: { _ in }
        )
        #expect(staleMerge.resolvedPreferredVolumeUnit == nil)

        // Legacy payload JSON without preferredVolumeUnit fields decodes cleanly
        let legacyJSON = """
        {"logs":[],"deletedLogIDs":[],"sentAt":1796600000,"schemaVersion":1}
        """
        let decodedLegacy = try JSONDecoder().decode(WatchSyncPayload.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.preferredVolumeUnit == nil)
        #expect(decodedLegacy.preferredVolumeUnitUpdatedAt == nil)
    }

    @Test("Siri executor converts fl oz input to ml, enforces upper bounds, and formats fl oz speech")
    @MainActor
    func siriFluidOunceInputAndSpeech() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let fixedDate = Date(timeIntervalSince1970: 1_796_700_000)

        let outcome = try HydroIntentExecutor.logWater(
            amount: 16,
            unit: .fluidOuncesUS,
            containerType: ContainerPreset.bottle.rawValue,
            source: .siri,
            modelContext: container.mainContext,
            defaults: defaults,
            referenceDate: fixedDate,
            locale: usEnglish
        )
        #expect(abs(Double(outcome.addedAmountMl) - 473.0) <= 1.0)

        let speechConfirm = HydroIntentExecutor.loggedConfirmationMessage(
            for: outcome,
            preference: .fluidOuncesUS,
            locale: usEnglish
        )
        #expect(speechConfirm.contains("16 fl oz"))

        let speechProgress = HydroIntentExecutor.progressSummaryMessage(
            for: outcome.snapshot,
            preference: .fluidOuncesUS,
            locale: usEnglish
        )
        #expect(speechProgress.contains("fl oz"))

        let speechRemaining = HydroIntentExecutor.remainingSummaryMessage(
            for: outcome.snapshot,
            preference: .fluidOuncesUS,
            locale: usEnglish
        )
        #expect(speechRemaining.contains("fl oz"))

        // Out-of-bounds fl oz (> 5000 ml) must fail validation instead of silently clamping
        #expect(throws: HydroIntentError.self) {
            try HydroIntentExecutor.logWater(
                amount: 200,
                unit: .fluidOuncesUS,
                source: .siri,
                modelContext: container.mainContext,
                defaults: defaults,
                referenceDate: fixedDate,
                locale: usEnglish
            )
        }
        #expect(throws: HydroIntentError.self) {
            try HydroIntentExecutor.logWater(
                amount: 0,
                unit: .fluidOuncesUS,
                source: .siri,
                modelContext: container.mainContext,
                defaults: defaults,
                referenceDate: fixedDate,
                locale: usEnglish
            )
        }
    }

    @Test("Spanish translations exist for dual volume unit settings and Siri prompts")
    func spanishUnitStringsPresent() {
        let es = Locale(identifier: "es")
        #expect(L10n.string("Volume Unit", locale: es) == "Unidad de volumen")
        #expect(L10n.string("Auto (System)", locale: es) == "Automático (sistema)")
        #expect(L10n.string("Metric (ml / L)", locale: es) == "Métrico (ml / L)")
        #expect(L10n.string("Milliliters (ml)", locale: es) == "Mililitros (ml)")
        #expect(L10n.string("Fluid Ounces (fl oz)", locale: es) == "Onzas líquidas (fl oz)")
        #expect(L10n.string("\("8.5 fl oz") left", locale: es) == "Quedan 8.5 fl oz")
        #expect(L10n.string("Goal: \("67.6 fl oz") / day", locale: es) == "Objetivo: 67.6 fl oz / día")
    }
}
