import Foundation

/// Platform-independent workout sample used to compute exercise hydration supplements.
struct WorkoutActivitySample: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let durationMinutes: Double
    let activeEnergyKcal: Double?
    let activityName: String?

    init(
        id: UUID = UUID(),
        startDate: Date,
        endDate: Date? = nil,
        durationMinutes: Double,
        activeEnergyKcal: Double? = nil,
        activityName: String? = nil
    ) {
        let clampedMinutes = max(0.0, durationMinutes.isFinite ? durationMinutes : 0.0)
        self.id = id
        self.startDate = startDate
        self.endDate = endDate ?? startDate.addingTimeInterval(clampedMinutes * 60.0)
        self.durationMinutes = clampedMinutes
        self.activeEnergyKcal = activeEnergyKcal
        self.activityName = activityName
    }
}

/// Platform-independent daily weather context used to compute heat/humidity hydration supplements.
struct DailyWeatherSnapshot: Codable, Equatable, Hashable, Sendable {
    let date: Date
    let temperatureCelsius: Double
    let highTemperatureCelsius: Double?
    let humidityPercent: Double?
    let conditionSymbolName: String?
    let fetchedAt: Date

    init(
        date: Date,
        temperatureCelsius: Double,
        highTemperatureCelsius: Double? = nil,
        humidityPercent: Double? = nil,
        conditionSymbolName: String? = nil,
        fetchedAt: Date = .now
    ) {
        self.date = date
        self.temperatureCelsius = temperatureCelsius
        self.highTemperatureCelsius = highTemperatureCelsius
        self.humidityPercent = humidityPercent
        self.conditionSymbolName = conditionSymbolName
        self.fetchedAt = fetchedAt
    }

    /// Peak effective temperature considered for hydration adjustment (`max(current, dailyHigh)`).
    var effectiveTemperatureCelsius: Double {
        max(temperatureCelsius, highTemperatureCelsius ?? temperatureCelsius)
    }
}

/// Opt-in configuration governing workout and weather adaptive daily goal suggestions.
struct AdaptiveGoalConfig: Codable, Equatable, Sendable {
    var workoutAdjustmentEnabled: Bool
    var weatherAdjustmentEnabled: Bool
    var autoApplyDailyAdjustment: Bool
    var maxCombinedAdjustmentMl: Double
    var stepMl: Double

    init(
        workoutAdjustmentEnabled: Bool = false,
        weatherAdjustmentEnabled: Bool = false,
        autoApplyDailyAdjustment: Bool = false,
        maxCombinedAdjustmentMl: Double = 1000.0,
        stepMl: Double = 50.0
    ) {
        self.workoutAdjustmentEnabled = workoutAdjustmentEnabled
        self.weatherAdjustmentEnabled = weatherAdjustmentEnabled
        self.autoApplyDailyAdjustment = autoApplyDailyAdjustment
        self.maxCombinedAdjustmentMl = max(0.0, maxCombinedAdjustmentMl)
        self.stepMl = max(1.0, stepMl)
    }

    static let `default` = AdaptiveGoalConfig()

    var hasAnySignalEnabled: Bool {
        workoutAdjustmentEnabled || weatherAdjustmentEnabled
    }
}

/// Persisted daily state for applied or dismissed adaptive adjustments; expires automatically at midnight.
struct AdaptiveDailyGoalState: Codable, Equatable, Sendable {
    var appliedAdjustmentMl: Double
    var appliedDate: Date?
    var dismissedDate: Date?

    init(
        appliedAdjustmentMl: Double = 0.0,
        appliedDate: Date? = nil,
        dismissedDate: Date? = nil
    ) {
        self.appliedAdjustmentMl = max(0.0, appliedAdjustmentMl)
        self.appliedDate = appliedDate
        self.dismissedDate = dismissedDate
    }

    static let empty = AdaptiveDailyGoalState()
}

/// Deterministic output of evaluating today's workouts, weather, and daily apply/dismiss state.
struct AdaptiveGoalEvaluation: Equatable, Sendable {
    let baseGoalMl: Double
    let workoutBonusMl: Double
    let weatherBonusMl: Double
    let suggestedAdjustmentMl: Double
    let appliedAdjustmentMl: Double
    let effectiveGoalMl: Double
    let hasPendingSuggestion: Bool
    let isAppliedToday: Bool
    let isDismissedToday: Bool
    let workoutMinutesToday: Double
    let effectiveTemperatureCelsius: Double?

    static func baseline(baseGoalMl: Double) -> AdaptiveGoalEvaluation {
        let clampedBase = min(HydrationCalculator.maxDailyGoalMl, max(HydrationCalculator.minDailyGoalMl, baseGoalMl))
        return AdaptiveGoalEvaluation(
            baseGoalMl: clampedBase,
            workoutBonusMl: 0,
            weatherBonusMl: 0,
            suggestedAdjustmentMl: 0,
            appliedAdjustmentMl: 0,
            effectiveGoalMl: clampedBase,
            hasPendingSuggestion: false,
            isAppliedToday: false,
            isDismissedToday: false,
            workoutMinutesToday: 0,
            effectiveTemperatureCelsius: nil
        )
    }
}

/// Pure, deterministic hydration goal adaptation engine for workout activity and warm/humid weather.
enum AdaptiveGoalEngine {
    static let baselineWorkoutRateMlPerHour: Double = 400.0

    /// Evaluates today's adaptive goal supplement with `50 ml` rounding, `+1,000 ml` combined cap,
    /// `5,000 ml` global cap, and automatic calendar-day (`00:00`) reset.
    static func evaluate(
        baseGoalMl: Double,
        workouts: [WorkoutActivitySample],
        weather: DailyWeatherSnapshot?,
        config: AdaptiveGoalConfig,
        dailyState: AdaptiveDailyGoalState?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> AdaptiveGoalEvaluation {
        let clampedBase = min(
            HydrationCalculator.maxDailyGoalMl,
            max(HydrationCalculator.minDailyGoalMl, baseGoalMl.isFinite ? baseGoalMl : 2000.0)
        )
        let step = max(1.0, config.stepMl)

        // 1. Workout supplement (~400 ml/h, optionally scaled up slightly for vigorous active energy).
        let todayWorkouts: [WorkoutActivitySample] = config.workoutAdjustmentEnabled
            ? workouts.filter { calendar.isDate($0.startDate, inSameDayAs: now) && $0.durationMinutes > 0 && $0.durationMinutes.isFinite }
            : []
        let workoutMinutesToday = todayWorkouts.reduce(0.0) { $0 + $1.durationMinutes }
        let rawWorkoutBonus = computeWorkoutSupplementMl(workouts: todayWorkouts)
        let workoutBonusMl = roundToStep(rawWorkoutBonus, step: step)

        // 2. Weather supplement (heat brackets + high-humidity bonus).
        let todayWeather: DailyWeatherSnapshot? = (config.weatherAdjustmentEnabled && weather != nil && calendar.isDate(weather!.date, inSameDayAs: now))
            ? weather
            : nil
        let rawWeatherBonus = computeWeatherSupplementMl(weather: todayWeather)
        let weatherBonusMl = roundToStep(rawWeatherBonus, step: step)

        // 3. Caps: <= maxCombinedAdjustmentMl (1,000 ml) and baseGoalMl + supplement <= 5,000 ml.
        let maxGlobalSupplement = max(0.0, HydrationCalculator.maxDailyGoalMl - clampedBase)
        let effectiveCap = min(max(0.0, config.maxCombinedAdjustmentMl), maxGlobalSupplement)
        let combinedRounded = roundToStep(workoutBonusMl + weatherBonusMl, step: step)
        let suggestedAdjustmentMl = min(combinedRounded, effectiveCap)

        // 4. Daily state (expires automatically when crossing calendar midnight).
        let isDismissedToday: Bool = {
            guard let dismissedDate = dailyState?.dismissedDate else { return false }
            return calendar.isDate(dismissedDate, inSameDayAs: now)
        }()

        let manuallyAppliedTodayMl: Double = {
            guard let state = dailyState,
                  let appliedDate = state.appliedDate,
                  calendar.isDate(appliedDate, inSameDayAs: now),
                  state.appliedAdjustmentMl > 0 else {
                return 0.0
            }
            return min(roundToStep(state.appliedAdjustmentMl, step: step), effectiveCap)
        }()

        let appliedAdjustmentMl: Double
        if config.autoApplyDailyAdjustment {
            if isDismissedToday {
                appliedAdjustmentMl = 0.0
            } else {
                appliedAdjustmentMl = max(manuallyAppliedTodayMl, suggestedAdjustmentMl)
            }
        } else {
            appliedAdjustmentMl = manuallyAppliedTodayMl
        }

        let isAppliedToday = appliedAdjustmentMl > 0
        let hasPendingSuggestion = suggestedAdjustmentMl > appliedAdjustmentMl && !isDismissedToday
        let effectiveGoalMl = min(
            HydrationCalculator.maxDailyGoalMl,
            max(HydrationCalculator.minDailyGoalMl, clampedBase + appliedAdjustmentMl)
        )

        return AdaptiveGoalEvaluation(
            baseGoalMl: clampedBase,
            workoutBonusMl: min(workoutBonusMl, effectiveCap),
            weatherBonusMl: min(weatherBonusMl, effectiveCap),
            suggestedAdjustmentMl: suggestedAdjustmentMl,
            appliedAdjustmentMl: appliedAdjustmentMl,
            effectiveGoalMl: effectiveGoalMl,
            hasPendingSuggestion: hasPendingSuggestion,
            isAppliedToday: isAppliedToday,
            isDismissedToday: isDismissedToday,
            workoutMinutesToday: workoutMinutesToday,
            effectiveTemperatureCelsius: todayWeather?.effectiveTemperatureCelsius
        )
    }

    static func roundToStep(_ value: Double, step: Double = 50.0) -> Double {
        guard value.isFinite, value > 0, step > 0 else { return 0.0 }
        return (value / step).rounded() * step
    }

    private static func computeWorkoutSupplementMl(workouts: [WorkoutActivitySample]) -> Double {
        let totalMinutes = workouts.reduce(0.0) { $0 + max(0.0, $1.durationMinutes) }
        guard totalMinutes > 0 else { return 0.0 }

        let baseMl = totalMinutes * (baselineWorkoutRateMlPerHour / 60.0)
        let energyWorkouts = workouts.compactMap { workout -> (minutes: Double, kcal: Double)? in
            guard let kcal = workout.activeEnergyKcal, kcal.isFinite, kcal > 0, workout.durationMinutes > 0 else {
                return nil
            }
            return (workout.durationMinutes, kcal)
        }
        guard !energyWorkouts.isEmpty else {
            return baseMl
        }

        let energyMinutes = energyWorkouts.reduce(0.0) { $0 + $1.minutes }
        let totalKcal = energyWorkouts.reduce(0.0) { $0 + $1.kcal }
        guard energyMinutes > 0 else { return baseMl }

        // Moderate activity (<= 7 kcal/min) uses baseline 400 ml/h; vigorous (> 7 kcal/min) scales smoothly up to 1.25x (500 ml/h).
        let kcalPerMinute = totalKcal / energyMinutes
        let intensityMultiplier: Double
        if kcalPerMinute > 7.0 {
            intensityMultiplier = 1.0 + min(0.25, ((kcalPerMinute - 7.0) / 5.0) * 0.25)
        } else {
            intensityMultiplier = 1.0
        }
        return baseMl * intensityMultiplier
    }

    private static func computeWeatherSupplementMl(weather: DailyWeatherSnapshot?) -> Double {
        guard let weather else { return 0.0 }
        let effectiveTemp = weather.effectiveTemperatureCelsius
        guard effectiveTemp.isFinite else { return 0.0 }

        var bonus: Double
        if effectiveTemp < 25.0 {
            bonus = 0.0
        } else if effectiveTemp < 30.0 {
            bonus = 200.0
        } else if effectiveTemp < 35.0 {
            bonus = 400.0
        } else {
            bonus = 600.0
        }

        if effectiveTemp >= 26.0, let humidity = weather.humidityPercent, humidity.isFinite, humidity >= 70.0 {
            bonus += 100.0
        }
        return bonus
    }
}
