import Foundation
import SwiftData

/// `@MainActor` coordinator managing opt-in Workout + Weather adaptive daily hydration targets,
/// shared `HydroWidgetStore` effective goal persistence, 60-minute weather caching, and midnight reset.
@MainActor
final class AdaptiveGoalCoordinator: ObservableObject {
    static let shared = AdaptiveGoalCoordinator()

    private static let weatherCacheTTLSeconds: TimeInterval = 3600.0

    @Published private(set) var config: AdaptiveGoalConfig
    @Published private(set) var dailyState: AdaptiveDailyGoalState
    @Published private(set) var evaluation: AdaptiveGoalEvaluation
    @Published private(set) var workoutPermissionStatus: HealthKitPermissionStatus
    @Published private(set) var weatherPermissionStatus: WeatherPermissionStatus
    @Published private(set) var weatherSnapshot: DailyWeatherSnapshot?
    @Published private(set) var workoutsToday: [WorkoutActivitySample] = []
    @Published private(set) var isRefreshing: Bool = false

    private let healthKitClient: any HealthKitClientProtocol
    private let weatherClient: any WeatherClientProtocol
    private let defaults: UserDefaults
    private weak var hydrationService: HydrationService?
    private let onEffectiveGoalChanged: (() -> Void)?

    init(
        healthKitClient: (any HealthKitClientProtocol)? = nil,
        weatherClient: (any WeatherClientProtocol)? = nil,
        defaults: UserDefaults? = nil,
        onEffectiveGoalChanged: (() -> Void)? = nil
    ) {
        if let healthKitClient {
            self.healthKitClient = healthKitClient
        } else {
            #if canImport(HealthKit) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
            self.healthKitClient = SystemHealthKitClient()
            #else
            self.healthKitClient = NoopHealthKitClient()
            #endif
        }

        if let weatherClient {
            self.weatherClient = weatherClient
        } else {
            #if canImport(WeatherKit) && canImport(CoreLocation) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
            self.weatherClient = SystemWeatherClient()
            #else
            self.weatherClient = NoopWeatherClient()
            #endif
        }

        #if os(iOS) || os(watchOS)
        let resolvedDefaults = defaults ?? HydroWidgetStore.sharedDefaults()
        #else
        let resolvedDefaults = defaults ?? .standard
        #endif
        self.defaults = resolvedDefaults
        self.onEffectiveGoalChanged = onEffectiveGoalChanged

        let loadedConfig = Self.loadConfig(from: resolvedDefaults)
        let loadedState = Self.loadDailyState(from: resolvedDefaults)
        let cachedWeather = Self.loadCachedWeather(from: resolvedDefaults, referenceDate: .now, calendar: .current)
        let baseGoal = HydroWidgetStore.baseDailyGoalMl(userDefaults: resolvedDefaults)

        self.config = loadedConfig
        self.dailyState = loadedState
        self.weatherSnapshot = cachedWeather
        self.workoutPermissionStatus = self.healthKitClient.isHealthDataAvailable ? .notDetermined : .unavailable
        #if canImport(WeatherKit) && canImport(CoreLocation) && !HYDRO_WIDGET_EXTENSION && !os(watchOS)
        self.weatherPermissionStatus = .notDetermined
        #else
        self.weatherPermissionStatus = weatherClient == nil ? .unavailable : .notDetermined
        #endif
        self.evaluation = AdaptiveGoalEngine.evaluate(
            baseGoalMl: baseGoal,
            workouts: [],
            weather: cachedWeather,
            config: loadedConfig,
            dailyState: loadedState,
            now: .now,
            calendar: .current
        )
        Self.persistDailyState(self.dailyState, evaluation: self.evaluation, to: resolvedDefaults)
    }

    func configure(hydrationService: HydrationService) {
        self.hydrationService = hydrationService
        recomputeForBaseGoalChange()
    }

    var baseGoalMl: Double {
        HydroWidgetStore.baseDailyGoalMl(userDefaults: defaults)
    }

    // MARK: - Passive Refresh (Zero Prompts)

    /// Checks current Workout & Weather authorization statuses without displaying any system prompt.
    func refreshPermissionsOnly() async {
        workoutPermissionStatus = await healthKitClient.workoutAuthorizationStatus()
        weatherPermissionStatus = await weatherClient.currentPermissionStatus()
    }

    /// Refreshes enabled signals passively without prompting the user. Clears stale yesterday state on day rollover.
    func refreshIfEnabled(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async {
        // Always expire stale daily state and recompute first (handles midnight & DST cleanly).
        normalizeDailyStateIfRolledOver(referenceDate: referenceDate, calendar: calendar)
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)

        guard config.hasAnySignalEnabled else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if config.workoutAdjustmentEnabled {
            let status = await healthKitClient.workoutAuthorizationStatus()
            workoutPermissionStatus = status
            if status == .authorized {
                let startOfDay = calendar.startOfDay(for: referenceDate)
                let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)
                    ?? referenceDate.addingTimeInterval(86400)
                if let fetched = try? await healthKitClient.fetchWorkouts(from: startOfDay, to: endOfDay) {
                    workoutsToday = fetched
                }
            } else {
                workoutsToday = []
            }
        } else {
            workoutsToday = []
        }

        if config.weatherAdjustmentEnabled {
            let status = await weatherClient.currentPermissionStatus()
            weatherPermissionStatus = status
            if let cached = Self.loadCachedWeather(
                from: defaults,
                referenceDate: referenceDate,
                calendar: calendar
            ) {
                weatherSnapshot = cached
            } else if status == .authorized {
                if let fresh = try? await weatherClient.fetchWeatherIfAuthorized() {
                    weatherSnapshot = fresh
                    Self.saveCachedWeather(fresh, to: defaults)
                }
            } else {
                weatherSnapshot = nil
            }
        } else {
            weatherSnapshot = nil
        }

        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    // MARK: - Explicit Opt-In Toggles & Authorization

    /// Toggles Workout Adjustment; requests read-only HealthKit workout access only when explicitly enabled.
    @discardableResult
    func setWorkoutAdjustmentEnabled(
        _ enabled: Bool,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async -> Bool {
        config.workoutAdjustmentEnabled = enabled
        Self.saveConfig(config, to: defaults)

        guard enabled else {
            workoutsToday = []
            recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
            return true
        }

        var status = await healthKitClient.workoutAuthorizationStatus()
        if status == .notDetermined {
            if let requested = try? await healthKitClient.requestWorkoutAuthorization() {
                status = requested
            } else {
                status = await healthKitClient.workoutAuthorizationStatus()
            }
        }
        workoutPermissionStatus = status

        if status == .authorized {
            await refreshIfEnabled(referenceDate: referenceDate, calendar: calendar)
            return true
        } else {
            recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
            return false
        }
    }

    /// Toggles Weather Adjustment; requests Location + WeatherKit access only when explicitly enabled.
    @discardableResult
    func setWeatherAdjustmentEnabled(
        _ enabled: Bool,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) async -> Bool {
        config.weatherAdjustmentEnabled = enabled
        Self.saveConfig(config, to: defaults)

        guard enabled else {
            weatherSnapshot = nil
            recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
            return true
        }

        let currentStatus = await weatherClient.currentPermissionStatus()
        weatherPermissionStatus = currentStatus

        if currentStatus == .notDetermined {
            if let fetched = try? await weatherClient.requestAuthorizationAndFetchWeather() {
                weatherSnapshot = fetched
                Self.saveCachedWeather(fetched, to: defaults)
            }
            weatherPermissionStatus = await weatherClient.currentPermissionStatus()
        }

        await refreshIfEnabled(referenceDate: referenceDate, calendar: calendar)
        return weatherPermissionStatus == .authorized
    }

    func setAutoApplyDailyAdjustment(
        _ enabled: Bool,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        config.autoApplyDailyAdjustment = enabled
        Self.saveConfig(config, to: defaults)
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    @discardableResult
    func authorizeWorkouts() async -> HealthKitPermissionStatus {
        let status: HealthKitPermissionStatus
        if let requested = try? await healthKitClient.requestWorkoutAuthorization() {
            status = requested
        } else {
            status = await healthKitClient.workoutAuthorizationStatus()
        }
        workoutPermissionStatus = status
        if status == .authorized {
            await refreshIfEnabled()
        }
        return status
    }

    @discardableResult
    func authorizeWeather() async -> WeatherPermissionStatus {
        if let fetched = try? await weatherClient.requestAuthorizationAndFetchWeather() {
            weatherSnapshot = fetched
            Self.saveCachedWeather(fetched, to: defaults)
        }
        let status = await weatherClient.currentPermissionStatus()
        weatherPermissionStatus = status
        if status == .authorized {
            await refreshIfEnabled()
        }
        return status
    }

    // MARK: - Daily Apply / Dismiss / Reset Actions

    func applySuggestedAdjustmentToday(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
        guard evaluation.suggestedAdjustmentMl > 0 else { return }
        dailyState.appliedAdjustmentMl = evaluation.suggestedAdjustmentMl
        dailyState.appliedDate = referenceDate
        dailyState.dismissedDate = nil
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    func dismissSuggestedAdjustmentToday(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        dailyState.appliedAdjustmentMl = 0
        dailyState.appliedDate = nil
        dailyState.dismissedDate = referenceDate
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    func resetTodayAdjustment(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        dailyState.appliedAdjustmentMl = 0
        dailyState.appliedDate = nil
        dailyState.dismissedDate = config.autoApplyDailyAdjustment ? referenceDate : nil
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    func recomputeForBaseGoalChange(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) {
        recomputeEvaluation(referenceDate: referenceDate, calendar: calendar)
    }

    // MARK: - Internal State Computation & Persistence

    private func normalizeDailyStateIfRolledOver(
        referenceDate: Date,
        calendar: Calendar
    ) {
        var didExpire = false
        if let appliedDate = dailyState.appliedDate,
           !calendar.isDate(appliedDate, inSameDayAs: referenceDate) {
            dailyState.appliedAdjustmentMl = 0
            dailyState.appliedDate = nil
            didExpire = true
        }
        if let dismissedDate = dailyState.dismissedDate,
           !calendar.isDate(dismissedDate, inSameDayAs: referenceDate) {
            dailyState.dismissedDate = nil
            didExpire = true
        }
        if let weather = weatherSnapshot,
           !calendar.isDate(weather.date, inSameDayAs: referenceDate) {
            weatherSnapshot = nil
        }
        if didExpire {
            Self.persistDailyState(dailyState, evaluation: nil, to: defaults)
        }
    }

    private func recomputeEvaluation(
        referenceDate: Date,
        calendar: Calendar
    ) {
        let previousEffectiveGoal = evaluation.effectiveGoalMl
        normalizeDailyStateIfRolledOver(referenceDate: referenceDate, calendar: calendar)

        let nextEval = AdaptiveGoalEngine.evaluate(
            baseGoalMl: baseGoalMl,
            workouts: workoutsToday,
            weather: weatherSnapshot,
            config: config,
            dailyState: dailyState,
            now: referenceDate,
            calendar: calendar
        )

        if config.autoApplyDailyAdjustment && nextEval.isAppliedToday {
            dailyState.appliedAdjustmentMl = nextEval.appliedAdjustmentMl
            dailyState.appliedDate = referenceDate
        } else if !nextEval.isAppliedToday {
            dailyState.appliedAdjustmentMl = 0
            dailyState.appliedDate = nil
        }

        evaluation = nextEval
        Self.persistDailyState(dailyState, evaluation: nextEval, to: defaults)

        if abs(previousEffectiveGoal - nextEval.effectiveGoalMl) > 0.5 {
            hydrationService?.refreshWidgetSnapshot(dailyGoalMl: nextEval.effectiveGoalMl, forceReload: true)
            onEffectiveGoalChanged?()
        }
    }

    private static func loadConfig(from defaults: UserDefaults) -> AdaptiveGoalConfig {
        AdaptiveGoalConfig(
            workoutAdjustmentEnabled: defaults.bool(forKey: HydroWidgetStore.adaptiveWorkoutEnabledKey),
            weatherAdjustmentEnabled: defaults.bool(forKey: HydroWidgetStore.adaptiveWeatherEnabledKey),
            autoApplyDailyAdjustment: defaults.bool(forKey: HydroWidgetStore.adaptiveAutoApplyKey)
        )
    }

    private static func saveConfig(_ config: AdaptiveGoalConfig, to defaults: UserDefaults) {
        defaults.set(config.workoutAdjustmentEnabled, forKey: HydroWidgetStore.adaptiveWorkoutEnabledKey)
        defaults.set(config.weatherAdjustmentEnabled, forKey: HydroWidgetStore.adaptiveWeatherEnabledKey)
        defaults.set(config.autoApplyDailyAdjustment, forKey: HydroWidgetStore.adaptiveAutoApplyKey)
    }

    private static func loadDailyState(from defaults: UserDefaults) -> AdaptiveDailyGoalState {
        AdaptiveDailyGoalState(
            appliedAdjustmentMl: defaults.double(forKey: HydroWidgetStore.adaptiveAppliedMlKey),
            appliedDate: defaults.object(forKey: HydroWidgetStore.adaptiveAppliedDateKey) as? Date,
            dismissedDate: defaults.object(forKey: HydroWidgetStore.adaptiveDismissedDateKey) as? Date
        )
    }

    private static func persistDailyState(
        _ state: AdaptiveDailyGoalState,
        evaluation: AdaptiveGoalEvaluation?,
        to defaults: UserDefaults
    ) {
        let appliedMl = evaluation?.appliedAdjustmentMl ?? state.appliedAdjustmentMl
        if appliedMl > 0, let appliedDate = state.appliedDate {
            defaults.set(appliedMl, forKey: HydroWidgetStore.adaptiveAppliedMlKey)
            defaults.set(appliedDate, forKey: HydroWidgetStore.adaptiveAppliedDateKey)
        } else {
            defaults.removeObject(forKey: HydroWidgetStore.adaptiveAppliedMlKey)
            defaults.removeObject(forKey: HydroWidgetStore.adaptiveAppliedDateKey)
        }

        if let dismissedDate = state.dismissedDate {
            defaults.set(dismissedDate, forKey: HydroWidgetStore.adaptiveDismissedDateKey)
        } else {
            defaults.removeObject(forKey: HydroWidgetStore.adaptiveDismissedDateKey)
        }
    }

    private static func loadCachedWeather(
        from defaults: UserDefaults,
        referenceDate: Date,
        calendar: Calendar
    ) -> DailyWeatherSnapshot? {
        guard let data = defaults.data(forKey: HydroWidgetStore.adaptiveWeatherCacheKey),
              let snapshot = try? JSONDecoder().decode(DailyWeatherSnapshot.self, from: data),
              calendar.isDate(snapshot.date, inSameDayAs: referenceDate),
              referenceDate.timeIntervalSince(snapshot.fetchedAt) < weatherCacheTTLSeconds else {
            return nil
        }
        return snapshot
    }

    private static func saveCachedWeather(_ snapshot: DailyWeatherSnapshot, to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: HydroWidgetStore.adaptiveWeatherCacheKey)
        }
    }
}
