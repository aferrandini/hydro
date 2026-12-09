import Foundation

/// Broad time-of-day buckets used by `HabitLearningEngine`.
enum DaySlot: String, CaseIterable, Codable, Hashable, Sendable {
    case morning
    case midday
    case afternoon
    case eveningNight

    static func slot(forHour hour: Int) -> DaySlot {
        switch ReminderScheduler.clampHour(hour) {
        case 5...11:
            return .morning
        case 12...15:
            return .midday
        case 16...19:
            return .afternoon
        default:
            return .eveningNight
        }
    }

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .morning:
            return L10n.string("Morning", locale: locale)
        case .midday:
            return L10n.string("Midday", locale: locale)
        case .afternoon:
            return L10n.string("Afternoon", locale: locale)
        case .eveningNight:
            return L10n.string("Evening & Night", locale: locale)
        }
    }
}

/// Minimum data thresholds and smoothing configuration for `HabitLearningEngine`.
struct HabitAnalysisConfig: Equatable, Sendable {
    let minActiveDays: Int
    let minTotalLogs: Int
    let lookbackDays: Int
    let emaAlpha: Double

    static let `default` = HabitAnalysisConfig(
        minActiveDays: 5,
        minTotalLogs: 10,
        lookbackDays: 60,
        emaAlpha: 0.30
    )
}

/// Statistical hydration habit profile derived purely on-device from historical logs.
struct HabitProfile: Equatable, Sendable {
    let hasSufficientData: Bool
    let confidence: IntelligenceConfidence
    let confidenceScore: Double
    let activeDaysCount: Int
    let totalLogsCount: Int

    let typicalFirstIntakeMinutesFromMidnight: Int?
    let slotDistribution: [DaySlot: Double]
    let hourlyAverageMl: [Int: Double]
    let peakHours: [Int]
    let averageIntervalMinutes: Double?
    let medianIntervalMinutes: Double?
    let weekdayAverageMl: Double?
    let weekendAverageMl: Double?
    let weekendDeltaPercent: Double?
    let emaDailyIntakeMl: Double?

    var typicalFirstIntakeHour: Int? {
        typicalFirstIntakeMinutesFromMidnight.map { $0 / 60 }
    }

    var typicalFirstIntakeMinute: Int? {
        typicalFirstIntakeMinutesFromMidnight.map { $0 % 60 }
    }

    static func insufficient(activeDaysCount: Int, totalLogsCount: Int) -> HabitProfile {
        HabitProfile(
            hasSufficientData: false,
            confidence: .insufficient,
            confidenceScore: 0.0,
            activeDaysCount: activeDaysCount,
            totalLogsCount: totalLogsCount,
            typicalFirstIntakeMinutesFromMidnight: nil,
            slotDistribution: [:],
            hourlyAverageMl: [:],
            peakHours: [],
            averageIntervalMinutes: nil,
            medianIntervalMinutes: nil,
            weekdayAverageMl: nil,
            weekendAverageMl: nil,
            weekendDeltaPercent: nil,
            emaDailyIntakeMl: nil
        )
    }
}

/// Local statistical engine extracting hydration patterns with strict insufficient-data guards.
enum HabitLearningEngine {
    static func analyze(
        logs: [HydrationLogSample],
        referenceDate: Date = .now,
        config: HabitAnalysisConfig = .default,
        calendar: Calendar = .current
    ) -> HabitProfile {
        let endDay = calendar.startOfDay(for: referenceDate)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay.addingTimeInterval(86400)
        let lookbackStart = calendar.date(byAdding: .day, value: -(max(1, config.lookbackDays) - 1), to: endDay) ?? endDay

        let validLogs = logs.filter {
            $0.amountMl.isFinite &&
            $0.amountMl > 0 &&
            $0.timestamp >= lookbackStart &&
            $0.timestamp < nextDay
        }

        let groupedByDay = Dictionary(grouping: validLogs) { log in
            calendar.startOfDay(for: log.timestamp)
        }

        let activeDaysCount = groupedByDay.count
        let totalLogsCount = validLogs.count

        guard activeDaysCount >= config.minActiveDays,
              totalLogsCount >= config.minTotalLogs else {
            return .insufficient(activeDaysCount: activeDaysCount, totalLogsCount: totalLogsCount)
        }

        // 1. Typical first intake time (median minute-of-day across active days)
        var firstIntakeMinutes: [Int] = []
        var sameDayIntervalsMinutes: [Double] = []

        for (_, dayLogs) in groupedByDay {
            let sorted = dayLogs.sorted { $0.timestamp < $1.timestamp }
            if let first = sorted.first {
                let comps = calendar.dateComponents([.hour, .minute], from: first.timestamp)
                let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
                firstIntakeMinutes.append(minutes)
            }
            if sorted.count >= 2 {
                for index in 1..<sorted.count {
                    let gapMinutes = sorted[index].timestamp.timeIntervalSince(sorted[index - 1].timestamp) / 60.0
                    if gapMinutes >= 1.0 {
                        sameDayIntervalsMinutes.append(gapMinutes)
                    }
                }
            }
        }

        let typicalFirstMinutes = medianInt(firstIntakeMinutes)
        let averageInterval = sameDayIntervalsMinutes.isEmpty
            ? nil
            : sameDayIntervalsMinutes.reduce(0.0, +) / Double(sameDayIntervalsMinutes.count)
        let medianInterval = medianDouble(sameDayIntervalsMinutes)

        // 2. Day slot distribution & 24h average intake
        var slotTotals: [DaySlot: Double] = [:]
        var hourlyTotals: [Int: Double] = [:]
        var totalVolume = 0.0

        for log in validLogs {
            let hour = calendar.component(.hour, from: log.timestamp)
            let slot = DaySlot.slot(forHour: hour)
            slotTotals[slot, default: 0.0] += log.amountMl
            hourlyTotals[hour, default: 0.0] += log.amountMl
            totalVolume += log.amountMl
        }

        var slotDistribution: [DaySlot: Double] = [:]
        if totalVolume > 0 {
            for slot in DaySlot.allCases {
                slotDistribution[slot] = (slotTotals[slot] ?? 0.0) / totalVolume
            }
        }

        var hourlyAverageMl: [Int: Double] = [:]
        for hour in 0...23 {
            hourlyAverageMl[hour] = (hourlyTotals[hour] ?? 0.0) / Double(activeDaysCount)
        }

        let peakHours = hourlyAverageMl
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return lhs.key < rhs.key
            }
            .prefix(3)
            .map(\.key)

        // 3. Weekday vs weekend averages & EMA daily intake
        let orderedDays = groupedByDay.keys.sorted()
        var weekdayTotals: [Double] = []
        var weekendTotals: [Double] = []
        var emaDaily: Double?

        for day in orderedDays {
            let dayTotal = groupedByDay[day]?.reduce(0.0) { $0 + $1.amountMl } ?? 0.0
            if calendar.isDateInWeekend(day) {
                weekendTotals.append(dayTotal)
            } else {
                weekdayTotals.append(dayTotal)
            }

            if let currentEma = emaDaily {
                emaDaily = (config.emaAlpha * dayTotal) + ((1.0 - config.emaAlpha) * currentEma)
            } else {
                emaDaily = dayTotal
            }
        }

        let weekdayAvg = weekdayTotals.isEmpty ? nil : weekdayTotals.reduce(0.0, +) / Double(weekdayTotals.count)
        let weekendAvg = weekendTotals.isEmpty ? nil : weekendTotals.reduce(0.0, +) / Double(weekendTotals.count)
        let weekendDeltaPercent: Double?
        if let weekdayAvg, weekdayAvg > 0, let weekendAvg {
            weekendDeltaPercent = ((weekendAvg - weekdayAvg) / weekdayAvg) * 100.0
        } else {
            weekendDeltaPercent = nil
        }

        // 4. Confidence score (0.0...1.0)
        let dayCoverage = min(1.0, Double(activeDaysCount) / 21.0)
        let logDensity = min(1.0, Double(totalLogsCount) / 60.0)
        let confidenceScore = min(1.0, max(0.0, (dayCoverage * 0.6) + (logDensity * 0.4)))
        let confidence: IntelligenceConfidence
        if confidenceScore >= 0.75 {
            confidence = .high
        } else if confidenceScore >= 0.45 {
            confidence = .medium
        } else {
            confidence = .low
        }

        return HabitProfile(
            hasSufficientData: true,
            confidence: confidence,
            confidenceScore: confidenceScore,
            activeDaysCount: activeDaysCount,
            totalLogsCount: totalLogsCount,
            typicalFirstIntakeMinutesFromMidnight: typicalFirstMinutes,
            slotDistribution: slotDistribution,
            hourlyAverageMl: hourlyAverageMl,
            peakHours: peakHours,
            averageIntervalMinutes: averageInterval,
            medianIntervalMinutes: medianInterval,
            weekdayAverageMl: weekdayAvg,
            weekendAverageMl: weekendAvg,
            weekendDeltaPercent: weekendDeltaPercent,
            emaDailyIntakeMl: emaDaily
        )
    }

    // MARK: - Helpers

    private static func medianInt(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }

    private static func medianDouble(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }
}
