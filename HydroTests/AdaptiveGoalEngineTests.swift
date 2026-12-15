import Testing
import Foundation
@testable import Hydro

/// Deterministic in-memory mock implementing `WeatherClientProtocol` for P3 tests.
final class MockWeatherClient: WeatherClientProtocol, @unchecked Sendable {
    var status: WeatherPermissionStatus
    var requestedStatus: WeatherPermissionStatus?
    var snapshotToReturn: DailyWeatherSnapshot?
    var shouldThrow = false
    var currentStatusCallCount = 0
    var requestAuthorizationCallCount = 0
    var fetchIfAuthorizedCallCount = 0

    init(
        status: WeatherPermissionStatus = .notDetermined,
        requestedStatus: WeatherPermissionStatus? = nil,
        snapshotToReturn: DailyWeatherSnapshot? = nil
    ) {
        self.status = status
        self.requestedStatus = requestedStatus
        self.snapshotToReturn = snapshotToReturn
    }

    func currentPermissionStatus() async -> WeatherPermissionStatus {
        currentStatusCallCount += 1
        return status
    }

    func requestAuthorizationAndFetchWeather() async throws -> DailyWeatherSnapshot? {
        requestAuthorizationCallCount += 1
        if shouldThrow {
            throw NSError(domain: "com.ferrandini.hydro.tests", code: 10, userInfo: [NSLocalizedDescriptionKey: "Weather offline"])
        }
        if let requestedStatus {
            status = requestedStatus
        }
        guard status == .authorized else { return nil }
        return snapshotToReturn
    }

    func fetchWeatherIfAuthorized() async throws -> DailyWeatherSnapshot? {
        fetchIfAuthorizedCallCount += 1
        if shouldThrow {
            throw NSError(domain: "com.ferrandini.hydro.tests", code: 11, userInfo: [NSLocalizedDescriptionKey: "Weather offline"])
        }
        guard status == .authorized else { return nil }
        return snapshotToReturn
    }
}

@Suite("Adaptive Daily Goal Engine & Coordinator Tests")
struct AdaptiveGoalEngineTests {
    private let madridCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return cal
    }()

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.p3.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    // MARK: - 1. Workout Supplement & 50 ml Rounding

    @Test("Workout supplement computes ~400 ml/h with intensity scaling and rounds to 50 ml")
    func workoutSupplementCalculationAndRounding() {
        let now = madridCalendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12, minute: 0))!
        let yesterday = madridCalendar.date(byAdding: .day, value: -1, to: now)!

        let config = AdaptiveGoalConfig(
            workoutAdjustmentEnabled: true,
            weatherAdjustmentEnabled: false,
            autoApplyDailyAdjustment: false
        )

        // 45 min moderate run -> 300 ml; yesterday's workout ignored.
        let moderate = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [
                WorkoutActivitySample(startDate: now.addingTimeInterval(-3600), durationMinutes: 45, activeEnergyKcal: 270),
                WorkoutActivitySample(startDate: yesterday, durationMinutes: 90, activeEnergyKcal: 700)
            ],
            weather: nil,
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(moderate.workoutMinutesToday == 45)
        #expect(moderate.workoutBonusMl == 300)
        #expect(moderate.suggestedAdjustmentMl == 300)
        #expect(moderate.effectiveGoalMl == 2000) // not yet applied

        // 50 min vigorous workout (10 kcal/min -> 1.15x * 333.3 ml = 383.3 -> rounds to 400 ml).
        let vigorous = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [
                WorkoutActivitySample(startDate: now.addingTimeInterval(-1800), durationMinutes: 50, activeEnergyKcal: 500)
            ],
            weather: nil,
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(vigorous.workoutBonusMl == 400)
        #expect(vigorous.suggestedAdjustmentMl == 400)
    }

    // MARK: - 2. Weather Brackets & High Humidity Bonus

    @Test("Weather brackets (<25, 25..<30, 30..<35, >=35 C) and >=70% humidity bonus evaluate accurately")
    func weatherBracketsAndHumidity() {
        let now = madridCalendar.date(from: DateComponents(year: 2026, month: 7, day: 20, hour: 14, minute: 0))!
        let config = AdaptiveGoalConfig(workoutAdjustmentEnabled: false, weatherAdjustmentEnabled: true)

        let cool = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [],
            weather: DailyWeatherSnapshot(date: now, temperatureCelsius: 22, highTemperatureCelsius: 24, humidityPercent: 85),
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(cool.weatherBonusMl == 0)

        let warm = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [],
            weather: DailyWeatherSnapshot(date: now, temperatureCelsius: 27, highTemperatureCelsius: 28, humidityPercent: 50),
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(warm.weatherBonusMl == 200)

        let hotHumid = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [],
            weather: DailyWeatherSnapshot(date: now, temperatureCelsius: 29, highTemperatureCelsius: 33, humidityPercent: 72),
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(hotHumid.weatherBonusMl == 500) // +400 (30..<35 C via highTemperatureCelsius) + 100 humidity

        let extremeHeat = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2000,
            workouts: [],
            weather: DailyWeatherSnapshot(date: now, temperatureCelsius: 36, highTemperatureCelsius: 38, humidityPercent: 75),
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(extremeHeat.weatherBonusMl == 700) // +600 + 100 humidity
    }

    // MARK: - 3. Combined 1,000 ml Daily Cap & 5,000 ml Global Cap

    @Test("Combined boost is capped at +1,000 ml/day and total effective goal never exceeds 5,000 ml")
    func dailyAndGlobalCaps() {
        let now = madridCalendar.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 17, minute: 0))!
        let config = AdaptiveGoalConfig(
            workoutAdjustmentEnabled: true,
            weatherAdjustmentEnabled: true,
            autoApplyDailyAdjustment: true
        )
        let heavyWorkouts = [
            WorkoutActivitySample(startDate: now.addingTimeInterval(-7200), durationMinutes: 120, activeEnergyKcal: 1200)
        ]
        let extremeWeather = DailyWeatherSnapshot(date: now, temperatureCelsius: 37, humidityPercent: 80)

        // 1. Combined cap (+1,000 ml) when base goal = 2,500 ml -> 3,500 ml.
        let combinedCapped = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2500,
            workouts: heavyWorkouts,
            weather: extremeWeather,
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(combinedCapped.suggestedAdjustmentMl == 1000)
        #expect(combinedCapped.appliedAdjustmentMl == 1000)
        #expect(combinedCapped.effectiveGoalMl == 3500)

        // 2. Global cap (5,000 ml) when base goal = 4,600 ml -> max +400 ml -> 5,000 ml.
        let globalCapped = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 4600,
            workouts: heavyWorkouts,
            weather: extremeWeather,
            config: config,
            dailyState: nil,
            now: now,
            calendar: madridCalendar
        )
        #expect(globalCapped.suggestedAdjustmentMl == 400)
        #expect(globalCapped.appliedAdjustmentMl == 400)
        #expect(globalCapped.effectiveGoalMl == 5000)
    }

    // MARK: - 4. Midnight Reset, DST Rollover & Shared HydroWidgetStore Effective Goal

    @Test("Applied adaptive boost expires cleanly across midnight and DST rollover, keeping base goal intact")
    func midnightAndDSTRolloverResetsEffectiveGoal() throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Europe/Madrid DST spring-forward date: 2026-03-29 (23h day).
        let beforeMidnight = madridCalendar.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 23, minute: 45))!
        let afterMidnightDST = madridCalendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 0, minute: 15))!

        defaults.set(2200.0, forKey: HydroWidgetStore.dailyGoalKey)
        defaults.set(450.0, forKey: HydroWidgetStore.adaptiveAppliedMlKey)
        defaults.set(beforeMidnight, forKey: HydroWidgetStore.adaptiveAppliedDateKey)

        #expect(HydroWidgetStore.baseDailyGoalMl(userDefaults: defaults) == 2200)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults, referenceDate: beforeMidnight, calendar: madridCalendar) == 2650)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults, referenceDate: afterMidnightDST, calendar: madridCalendar) == 2200)

        let stateYesterday = AdaptiveDailyGoalState(
            appliedAdjustmentMl: 450,
            appliedDate: beforeMidnight,
            dismissedDate: beforeMidnight
        )
        let nextDayEval = AdaptiveGoalEngine.evaluate(
            baseGoalMl: 2200,
            workouts: [WorkoutActivitySample(startDate: beforeMidnight, durationMinutes: 60)],
            weather: DailyWeatherSnapshot(date: beforeMidnight, temperatureCelsius: 32),
            config: AdaptiveGoalConfig(workoutAdjustmentEnabled: true, weatherAdjustmentEnabled: true),
            dailyState: stateYesterday,
            now: afterMidnightDST,
            calendar: madridCalendar
        )
        #expect(nextDayEval.appliedAdjustmentMl == 0)
        #expect(!nextDayEval.isAppliedToday)
        #expect(!nextDayEval.isDismissedToday)
        #expect(nextDayEval.effectiveGoalMl == 2200)
    }

    // MARK: - 5. Coordinator Zero-Prompt Guarantee, Offline Fallback & Manual vs Auto-Apply

    @Test("Coordinator performs zero prompts when disabled and degrades gracefully when offline/denied")
    @MainActor
    func coordinatorZeroPromptAndGracefulDegradation() async throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let hkClient = MockHealthKitClient(
            isAvailable: true,
            workoutAuthStatus: .notDetermined,
            requestedWorkoutAuthStatus: .authorized
        )
        let weatherClient = MockWeatherClient(
            status: .notDetermined,
            requestedStatus: .authorized,
            snapshotToReturn: nil
        )

        let coordinator = AdaptiveGoalCoordinator(
            healthKitClient: hkClient,
            weatherClient: weatherClient,
            defaults: defaults
        )

        // Launch passive refresh with both signals disabled -> ZERO prompts, ZERO workout/weather fetches.
        await coordinator.refreshIfEnabled()
        #expect(hkClient.requestWorkoutAuthCallCount == 0)
        #expect(hkClient.fetchWorkoutsCallCount == 0)
        #expect(weatherClient.requestAuthorizationCallCount == 0)
        #expect(weatherClient.fetchIfAuthorizedCallCount == 0)
        #expect(coordinator.evaluation.effectiveGoalMl == 2000)

        // Enable signals when offline/throwing -> degrades gracefully without crashing or corrupting base goal.
        hkClient.shouldThrowOnWorkoutFetch = true
        weatherClient.shouldThrow = true
        _ = await coordinator.setWorkoutAdjustmentEnabled(true)
        _ = await coordinator.setWeatherAdjustmentEnabled(true)

        #expect(hkClient.requestWorkoutAuthCallCount == 1)
        #expect(weatherClient.requestAuthorizationCallCount == 1)
        #expect(coordinator.evaluation.suggestedAdjustmentMl == 0)
        #expect(coordinator.evaluation.effectiveGoalMl == 2000)
    }

    @Test("Coordinator supports manual Apply/Dismiss and Auto-Apply persisting into HydroWidgetStore")
    @MainActor
    func coordinatorApplyDismissAndAutoApplyPersistence() async throws {
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let now = madridCalendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 15, minute: 0))!
        defaults.set(2000.0, forKey: HydroWidgetStore.dailyGoalKey)

        let hkClient = MockHealthKitClient(
            isAvailable: true,
            workoutAuthStatus: .authorized
        )
        hkClient.workouts = [
            WorkoutActivitySample(startDate: now.addingTimeInterval(-3600), durationMinutes: 60, activeEnergyKcal: 360)
        ]

        let weatherClient = MockWeatherClient(
            status: .authorized,
            snapshotToReturn: DailyWeatherSnapshot(
                date: now,
                temperatureCelsius: 31,
                highTemperatureCelsius: 32,
                humidityPercent: 75,
                fetchedAt: now
            )
        )

        let coordinator = AdaptiveGoalCoordinator(
            healthKitClient: hkClient,
            weatherClient: weatherClient,
            defaults: defaults
        )

        _ = await coordinator.setWorkoutAdjustmentEnabled(true, referenceDate: now, calendar: madridCalendar)
        _ = await coordinator.setWeatherAdjustmentEnabled(true, referenceDate: now, calendar: madridCalendar)

        // Workout 60 min (+400 ml) + Weather 32 C & 75% humidity (+400 + 100 = +500 ml) = +900 ml pending.
        #expect(coordinator.evaluation.workoutBonusMl == 400)
        #expect(coordinator.evaluation.weatherBonusMl == 500)
        #expect(coordinator.evaluation.suggestedAdjustmentMl == 900)
        #expect(coordinator.evaluation.hasPendingSuggestion)
        #expect(coordinator.evaluation.effectiveGoalMl == 2000)

        // Apply Today -> persists into HydroWidgetStore.effectiveDailyGoalMl.
        coordinator.applySuggestedAdjustmentToday(referenceDate: now, calendar: madridCalendar)
        #expect(coordinator.evaluation.isAppliedToday)
        #expect(coordinator.evaluation.effectiveGoalMl == 2900)
        #expect(HydroWidgetStore.baseDailyGoalMl(userDefaults: defaults) == 2000)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults, referenceDate: now, calendar: madridCalendar) == 2900)

        // Dismiss -> reverts today's boost back to 2000 ml.
        coordinator.dismissSuggestedAdjustmentToday(referenceDate: now, calendar: madridCalendar)
        #expect(coordinator.evaluation.isDismissedToday)
        #expect(!coordinator.evaluation.hasPendingSuggestion)
        #expect(coordinator.evaluation.effectiveGoalMl == 2000)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults, referenceDate: now, calendar: madridCalendar) == 2000)

        // Reset and toggle Auto-Apply -> applies +900 ml automatically on next day or un-dismissed evaluation.
        let nextDay = madridCalendar.date(byAdding: .day, value: 1, to: now)!
        hkClient.workouts = [
            WorkoutActivitySample(startDate: nextDay.addingTimeInterval(-1800), durationMinutes: 30)
        ]
        weatherClient.snapshotToReturn = DailyWeatherSnapshot(
            date: nextDay,
            temperatureCelsius: 27,
            humidityPercent: 40,
            fetchedAt: nextDay
        )
        coordinator.setAutoApplyDailyAdjustment(true, referenceDate: nextDay, calendar: madridCalendar)
        await coordinator.refreshIfEnabled(referenceDate: nextDay, calendar: madridCalendar)

        #expect(coordinator.evaluation.workoutBonusMl == 200)
        #expect(coordinator.evaluation.weatherBonusMl == 200)
        #expect(coordinator.evaluation.appliedAdjustmentMl == 400)
        #expect(coordinator.evaluation.effectiveGoalMl == 2400)
        #expect(HydroWidgetStore.effectiveDailyGoalMl(userDefaults: defaults, referenceDate: nextDay, calendar: madridCalendar) == 2400)
    }

    // MARK: - 6. Spanish Localization

    @Test("Adaptive daily goal strings translate cleanly to Spanish")
    func spanishLocalization() {
        let spanish = Locale(identifier: "es")
        #expect(L10n.string("Adaptive Daily Goal", locale: spanish) == "Objetivo diario adaptativo")
        #expect(L10n.string("Workout Adjustment", locale: spanish) == "Ajuste por entrenamiento")
        #expect(L10n.string("Weather Adjustment", locale: spanish) == "Ajuste por clima")
        #expect(L10n.string("Auto-Apply Daily Supplement", locale: spanish) == "Aplicar suplemento automáticamente")
        #expect(L10n.string("Apply Today", locale: spanish) == "Aplicar hoy")
        #expect(L10n.string("Suggested Boost: +\(400) ml", locale: spanish) == "Ajuste sugerido: +400 ml")
        #expect(L10n.string("Adaptive Goal Active: +\(400) ml", locale: spanish) == "Objetivo adaptativo activo: +400 ml")
    }
}
