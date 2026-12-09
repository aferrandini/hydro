import Foundation

/// Selectable historical time horizons on the History tab.
enum HistoryTimeRange: String, CaseIterable, Identifiable, Codable, Sendable {
    case sevenDays
    case thirtyDays
    case twelveMonths

    var id: String { rawValue }

    var localizedShortTitle: String {
        localizedShortTitle(locale: nil)
    }

    func localizedShortTitle(locale: Locale?) -> String {
        switch self {
        case .sevenDays:
            return L10n.string("7D", locale: locale)
        case .thirtyDays:
            return L10n.string("30D", locale: locale)
        case .twelveMonths:
            return L10n.string("12M", locale: locale)
        }
    }

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .sevenDays:
            return L10n.string("7 Days", locale: locale)
        case .thirtyDays:
            return L10n.string("30 Days", locale: locale)
        case .twelveMonths:
            return L10n.string("12 Months", locale: locale)
        }
    }
}

/// Distinguishes days with zero logged entries from days that have logs below or meeting the daily target.
enum DayCompletionStatus: String, CaseIterable, Codable, Sendable {
    case noData
    case belowGoal
    case goalMet

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .noData:
            return L10n.string("No data", locale: locale)
        case .belowGoal:
            return L10n.string("Below goal", locale: locale)
        case .goalMet:
            return L10n.string("Goal met", locale: locale)
        }
    }
}

/// Aggregated statistics for a single calendar day.
struct DayStatistics: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let totalMl: Double
    let logCount: Int
    let status: DayCompletionStatus
}

/// Aggregated statistics for a single calendar month across a 12-month horizon.
struct MonthStatistics: Identifiable, Equatable, Sendable {
    var id: Date { monthStart }
    let monthStart: Date
    let totalMl: Double
    let averageMlPerActiveDay: Double
    let activeDaysCount: Int
    let daysGoalMetCount: Int
    let status: DayCompletionStatus
}

/// Single day cell inside a 7-column monthly calendar grid.
struct CalendarDayCell: Identifiable, Equatable, Sendable {
    var id: Date { date }
    let date: Date
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    let totalMl: Double
    let logCount: Int
    let status: DayCompletionStatus
}

/// Comparison between current N-day window and immediately preceding N-day window.
struct PeriodComparison: Equatable, Sendable {
    let periodDays: Int
    let currentPeriodAverageMl: Double
    let currentPeriodTotalMl: Double
    let currentActiveDaysCount: Int
    let previousPeriodAverageMl: Double
    let previousPeriodTotalMl: Double
    let previousActiveDaysCount: Int
    let deltaPercent: Double?
}

/// Complete statistical summary produced by `StatisticsEngine`.
struct HydrationStatisticsSummary: Equatable, Sendable {
    let averageMlPerActiveDay: Double
    let averageMlAcross7Days: Double
    let compliancePercentage: Double
    let daysWithDataCount: Int
    let daysGoalMetCount: Int
    let daysBelowGoalCount: Int
    let daysWithoutDataCount: Int
    let currentStreakDays: Int
    let bestStreakDays: Int
    let weeklyComparison: PeriodComparison
    let monthlyComparison: PeriodComparison
    let yearlyComparison: PeriodComparison
    let hourlyDistribution: [Int: Double]
    let last7Days: [DayStatistics]
    let last30Days: [DayStatistics]
    let last12Months: [MonthStatistics]
    let dayStatusByDate: [Date: DayCompletionStatus]
}

/// Central deterministic statistics engine replacing ad-hoc view calculations.
enum StatisticsEngine {
    static func summarize(
        logs: [HydrationLogSample],
        dailyGoalMl: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> HydrationStatisticsSummary {
        let validLogs = logs.filter { $0.amountMl.isFinite && $0.amountMl > 0 }
        let groupedByDay = Dictionary(grouping: validLogs) { log in
            calendar.startOfDay(for: log.timestamp)
        }

        let todayStart = calendar.startOfDay(for: referenceDate)

        func dayStats(for dayStart: Date) -> DayStatistics {
            let entries = groupedByDay[dayStart] ?? []
            let total = entries.reduce(0.0) { $0 + $1.amountMl }
            let status: DayCompletionStatus
            if entries.isEmpty {
                status = .noData
            } else if HydrationCalculator.isGoalMet(totalMl: total, goalMl: dailyGoalMl) {
                status = .goalMet
            } else {
                status = .belowGoal
            }
            return DayStatistics(
                date: dayStart,
                totalMl: total,
                logCount: entries.count,
                status: status
            )
        }

        // 1. 7-day & 30-day rolling windows (oldest to newest)
        let last7Days = (0..<7).reversed().map { offset -> DayStatistics in
            let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return dayStats(for: calendar.startOfDay(for: date))
        }

        let last30Days = (0..<30).reversed().map { offset -> DayStatistics in
            let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return dayStats(for: calendar.startOfDay(for: date))
        }

        // 2. 12-month aggregation (oldest to newest)
        let currentMonthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: todayStart)
        ) ?? todayStart

        let last12Months: [MonthStatistics] = (0..<12).reversed().map { monthsAgo in
            let monthStart = calendar.date(byAdding: .month, value: -monthsAgo, to: currentMonthStart) ?? currentMonthStart
            return buildMonthStatistics(
                monthStart: monthStart,
                groupedByDay: groupedByDay,
                dailyGoalMl: dailyGoalMl,
                calendar: calendar
            )
        }

        // 3. All-time status breakdown across active calendar span
        var dayStatusByDate: [Date: DayCompletionStatus] = [:]
        for (dayStart, _) in groupedByDay {
            dayStatusByDate[dayStart] = dayStats(for: dayStart).status
        }

        let last7Active = last7Days.filter { $0.status != .noData }
        let daysWithDataCount = last7Active.count
        let daysGoalMetCount = last7Active.filter { $0.status == .goalMet }.count
        let daysBelowGoalCount = last7Active.filter { $0.status == .belowGoal }.count
        let daysWithoutDataCount = last7Days.filter { $0.status == .noData }.count

        let compliancePercentage: Double = daysWithDataCount > 0
            ? (Double(daysGoalMetCount) / Double(daysWithDataCount)) * 100.0
            : 0.0

        let averageMlPerActiveDay: Double = daysWithDataCount > 0
            ? last7Active.reduce(0.0) { $0 + $1.totalMl } / Double(daysWithDataCount)
            : 0.0

        let averageMlAcross7Days = last7Days.reduce(0.0) { $0 + $1.totalMl } / Double(max(1, last7Days.count))

        // 4. Streaks across entire available log history up to referenceDate
        let (currentStreakDays, bestStreakDays) = computeStreaks(
            groupedByDay: groupedByDay,
            dailyGoalMl: dailyGoalMl,
            todayStart: todayStart,
            calendar: calendar
        )

        // 5. Period comparisons (7d vs prior 7d, 30d vs prior 30d, 365d vs prior 365d)
        let weeklyComparison = comparePeriods(
            periodDays: 7,
            todayStart: todayStart,
            dayStatsBuilder: dayStats(for:),
            calendar: calendar
        )

        let monthlyComparison = comparePeriods(
            periodDays: 30,
            todayStart: todayStart,
            dayStatsBuilder: dayStats(for:),
            calendar: calendar
        )

        let yearlyComparison = comparePeriods(
            periodDays: 365,
            todayStart: todayStart,
            dayStatsBuilder: dayStats(for:),
            calendar: calendar
        )

        // 6. 24-hour distribution across all valid logs
        var hourlyDistribution: [Int: Double] = [:]
        for hour in 0...23 {
            hourlyDistribution[hour] = 0.0
        }
        for log in validLogs {
            let hour = calendar.component(.hour, from: log.timestamp)
            hourlyDistribution[hour, default: 0.0] += log.amountMl
        }

        return HydrationStatisticsSummary(
            averageMlPerActiveDay: averageMlPerActiveDay,
            averageMlAcross7Days: averageMlAcross7Days,
            compliancePercentage: compliancePercentage,
            daysWithDataCount: daysWithDataCount,
            daysGoalMetCount: daysGoalMetCount,
            daysBelowGoalCount: daysBelowGoalCount,
            daysWithoutDataCount: daysWithoutDataCount,
            currentStreakDays: currentStreakDays,
            bestStreakDays: bestStreakDays,
            weeklyComparison: weeklyComparison,
            monthlyComparison: monthlyComparison,
            yearlyComparison: yearlyComparison,
            hourlyDistribution: hourlyDistribution,
            last7Days: last7Days,
            last30Days: last30Days,
            last12Months: last12Months,
            dayStatusByDate: dayStatusByDate
        )
    }

    /// Generates a padded 7-column calendar grid for the month containing `monthDate`.
    static func calendarMonthGrid(
        for monthDate: Date,
        logs: [HydrationLogSample],
        dailyGoalMl: Double,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [CalendarDayCell] {
        let validLogs = logs.filter { $0.amountMl.isFinite && $0.amountMl > 0 }
        let groupedByDay = Dictionary(grouping: validLogs) { log in
            calendar.startOfDay(for: log.timestamp)
        }

        let monthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: monthDate)
        ) ?? calendar.startOfDay(for: monthDate)

        guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else {
            return []
        }

        let daysInMonth = dayRange.count
        let firstWeekdayOfMonth = calendar.component(.weekday, from: monthStart)
        let leadingPadding = (firstWeekdayOfMonth - calendar.firstWeekday + 7) % 7
        let totalUnpadded = leadingPadding + daysInMonth
        let trailingPadding = (7 - (totalUnpadded % 7)) % 7
        let totalCells = totalUnpadded + trailingPadding

        let todayStart = calendar.startOfDay(for: referenceDate)

        return (0..<totalCells).map { index in
            let dayOffset = index - leadingPadding
            let cellDate = calendar.startOfDay(
                for: calendar.date(byAdding: .day, value: dayOffset, to: monthStart) ?? monthStart
            )
            let isCurrentMonth = dayOffset >= 0 && dayOffset < daysInMonth
            let dayNumber = calendar.component(.day, from: cellDate)
            let isToday = calendar.isDate(cellDate, inSameDayAs: todayStart)

            let entries = groupedByDay[cellDate] ?? []
            let total = entries.reduce(0.0) { $0 + $1.amountMl }
            let status: DayCompletionStatus
            if entries.isEmpty {
                status = .noData
            } else if HydrationCalculator.isGoalMet(totalMl: total, goalMl: dailyGoalMl) {
                status = .goalMet
            } else {
                status = .belowGoal
            }

            return CalendarDayCell(
                date: cellDate,
                dayNumber: dayNumber,
                isCurrentMonth: isCurrentMonth,
                isToday: isToday,
                totalMl: total,
                logCount: entries.count,
                status: status
            )
        }
    }

    // MARK: - Private Helpers

    private static func buildMonthStatistics(
        monthStart: Date,
        groupedByDay: [Date: [HydrationLogSample]],
        dailyGoalMl: Double,
        calendar: Calendar
    ) -> MonthStatistics {
        guard let nextMonthStart = calendar.date(byAdding: .month, value: 1, to: monthStart) else {
            return MonthStatistics(
                monthStart: monthStart,
                totalMl: 0,
                averageMlPerActiveDay: 0,
                activeDaysCount: 0,
                daysGoalMetCount: 0,
                status: .noData
            )
        }

        let monthDays = groupedByDay.keys.filter { $0 >= monthStart && $0 < nextMonthStart }
        guard !monthDays.isEmpty else {
            return MonthStatistics(
                monthStart: monthStart,
                totalMl: 0,
                averageMlPerActiveDay: 0,
                activeDaysCount: 0,
                daysGoalMetCount: 0,
                status: .noData
            )
        }

        var totalMl = 0.0
        var goalMetCount = 0
        for day in monthDays {
            let dayTotal = (groupedByDay[day] ?? []).reduce(0.0) { $0 + $1.amountMl }
            totalMl += dayTotal
            if HydrationCalculator.isGoalMet(totalMl: dayTotal, goalMl: dailyGoalMl) {
                goalMetCount += 1
            }
        }

        let activeDaysCount = monthDays.count
        let avgActive = totalMl / Double(activeDaysCount)
        let status: DayCompletionStatus = HydrationCalculator.isGoalMet(totalMl: avgActive, goalMl: dailyGoalMl)
            ? .goalMet
            : .belowGoal

        return MonthStatistics(
            monthStart: monthStart,
            totalMl: totalMl,
            averageMlPerActiveDay: avgActive,
            activeDaysCount: activeDaysCount,
            daysGoalMetCount: goalMetCount,
            status: status
        )
    }

    private static func comparePeriods(
        periodDays: Int,
        todayStart: Date,
        dayStatsBuilder: (Date) -> DayStatistics,
        calendar: Calendar
    ) -> PeriodComparison {
        let currentStats = (0..<periodDays).map { offset -> DayStatistics in
            let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return dayStatsBuilder(calendar.startOfDay(for: date))
        }
        let previousStats = (periodDays..<(periodDays * 2)).map { offset -> DayStatistics in
            let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            return dayStatsBuilder(calendar.startOfDay(for: date))
        }

        let currentActive = currentStats.filter { $0.status != .noData }
        let previousActive = previousStats.filter { $0.status != .noData }

        let currentTotal = currentStats.reduce(0.0) { $0 + $1.totalMl }
        let previousTotal = previousStats.reduce(0.0) { $0 + $1.totalMl }

        let currentAvg = currentActive.isEmpty ? 0.0 : currentTotal / Double(currentActive.count)
        let previousAvg = previousActive.isEmpty ? 0.0 : previousTotal / Double(previousActive.count)

        let deltaPercent: Double?
        if previousAvg > 0, !currentActive.isEmpty {
            deltaPercent = ((currentAvg - previousAvg) / previousAvg) * 100.0
        } else {
            deltaPercent = nil
        }

        return PeriodComparison(
            periodDays: periodDays,
            currentPeriodAverageMl: currentAvg,
            currentPeriodTotalMl: currentTotal,
            currentActiveDaysCount: currentActive.count,
            previousPeriodAverageMl: previousAvg,
            previousPeriodTotalMl: previousTotal,
            previousActiveDaysCount: previousActive.count,
            deltaPercent: deltaPercent
        )
    }

    private static func computeStreaks(
        groupedByDay: [Date: [HydrationLogSample]],
        dailyGoalMl: Double,
        todayStart: Date,
        calendar: Calendar
    ) -> (current: Int, best: Int) {
        guard dailyGoalMl > 0 else { return (0, 0) }

        let goalMetDays: [Date] = groupedByDay.compactMap { day, logs in
            let total = logs.reduce(0.0) { $0 + $1.amountMl }
            return HydrationCalculator.isGoalMet(totalMl: total, goalMl: dailyGoalMl) ? day : nil
        }
        .filter { $0 <= todayStart }
        .sorted()

        guard !goalMetDays.isEmpty else { return (0, 0) }
        let metSet = Set(goalMetDays)

        var best = 0
        var run = 0
        var previousMetDay: Date?

        for day in goalMetDays {
            if let prev = previousMetDay,
               let expectedNext = calendar.date(byAdding: .day, value: 1, to: prev),
               calendar.isDate(expectedNext, inSameDayAs: day) {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previousMetDay = day
        }

        var cursor: Date?
        if metSet.contains(todayStart) {
            cursor = todayStart
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: todayStart),
                  metSet.contains(calendar.startOfDay(for: yesterday)) {
            cursor = calendar.startOfDay(for: yesterday)
        }

        var current = 0
        while let day = cursor, metSet.contains(day) {
            current += 1
            if let prev = calendar.date(byAdding: .day, value: -1, to: day) {
                cursor = calendar.startOfDay(for: prev)
            } else {
                cursor = nil
            }
        }

        return (current, best)
    }
}
