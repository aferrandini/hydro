import Testing
import Foundation
@testable import Hydro

@Suite("Hydro 2.0 Intelligence Engines Tests")
struct IntelligenceEnginesTests {
    private let spanish = Locale(identifier: "es")

    private func makeCalendar(timeZoneID: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID)!
        calendar.firstWeekday = 2 // Monday
        return calendar
    }

    private func makeDate(
        year: Int = 2026,
        month: Int = 12,
        day: Int = 9,
        hour: Int,
        minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)!
    }

    // MARK: - 1. HydrationPaceEngine

    @Test("HydrationPaceEngine classifies ahead, onTrack, slightlyBehind, and behind accurately")
    func paceEngineStatusClassification() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        // Midpoint of 08:00...22:00 (14h) is 15:00 -> expected = 1000 ml for 2000 ml goal
        let midpoint = makeDate(hour: 15, minute: 0, calendar: calendar)

        let ahead = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: midpoint, actualIntakeMl: 1200, calendar: calendar
        )
        #expect(abs(ahead.expectedMl - 1000.0) < 0.1)
        #expect(ahead.status == .ahead)
        #expect(abs(ahead.deltaMl - 200.0) < 0.1)
        #expect(ahead.isWithinActiveWindow)

        let onTrack = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: midpoint, actualIntakeMl: 950, calendar: calendar
        )
        #expect(onTrack.status == .onTrack)

        let slightlyBehind = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: midpoint, actualIntakeMl: 800, calendar: calendar
        )
        #expect(slightlyBehind.status == .slightlyBehind)

        let behind = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: midpoint, actualIntakeMl: 500, calendar: calendar
        )
        #expect(behind.status == .behind)
    }

    @Test("HydrationPaceEngine handles overnight wrap-around schedule crossing midnight (22:00 to 06:00)")
    func paceEngineOvernightSchedule() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        // Shift starts Dec 9 22:00 and ends Dec 10 06:00 (8h). At Dec 10 02:00, elapsed = 4h (50%).
        let shiftMidpoint = makeDate(day: 10, hour: 2, minute: 0, calendar: calendar)
        let shiftLogs = [
            HydrationLogSample(timestamp: makeDate(day: 9, hour: 22, minute: 30, calendar: calendar), amountMl: 500),
            HydrationLogSample(timestamp: makeDate(day: 10, hour: 1, minute: 0, calendar: calendar), amountMl: 500),
            // Unrelated afternoon log from Dec 9 before shift must NOT be counted in this overnight shift
            HydrationLogSample(timestamp: makeDate(day: 9, hour: 14, minute: 0, calendar: calendar), amountMl: 750)
        ]

        let evaluation = HydrationPaceEngine.evaluate(
            logs: shiftLogs,
            dailyGoalMl: 2000,
            startHour: 22,
            endHour: 6,
            now: shiftMidpoint,
            calendar: calendar
        )

        #expect(evaluation.isWithinActiveWindow)
        #expect(abs(evaluation.elapsedFraction - 0.5) < 0.001)
        #expect(abs(evaluation.expectedMl - 1000.0) < 0.1)
        #expect(evaluation.actualMl == 1000.0)
        #expect(evaluation.status == .onTrack)
    }

    @Test("HydrationPaceEngine respects calendar timezone differences and goal modifications")
    func paceEngineTimezonesAndModifiedGoal() {
        let tokyoCal = makeCalendar(timeZoneID: "Asia/Tokyo")
        let nyCal = makeCalendar(timeZoneID: "America/New_York")

        // 15:00 local time in each timezone = 50% of 08:00...22:00
        let tokyo3pm = makeDate(hour: 15, minute: 0, calendar: tokyoCal)
        let ny3pm = makeDate(hour: 15, minute: 0, calendar: nyCal)

        let tokyoEval = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: tokyo3pm, actualIntakeMl: 1000, calendar: tokyoCal
        )
        let nyEval = HydrationPaceEngine.evaluate(
            dailyGoalMl: 3000, startHour: 8, endHour: 22, now: ny3pm, actualIntakeMl: 1000, calendar: nyCal
        )

        #expect(tokyoEval.status == .onTrack)
        // Goal modified upward to 3000 -> expected at 15:00 is 1500, actual 1000 -> -33% -> behind
        #expect(abs(nyEval.expectedMl - 1500.0) < 0.1)
        #expect(nyEval.status == .behind)

        // Goal modified downward to 1000 -> goal already met
        let loweredEval = HydrationPaceEngine.evaluate(
            dailyGoalMl: 1000, startHour: 8, endHour: 22, now: ny3pm, actualIntakeMl: 1000, calendar: nyCal
        )
        #expect(loweredEval.isGoalReached)
        #expect(loweredEval.status == .ahead)
    }

    // MARK: - 2. HabitLearningEngine

    @Test("HabitLearningEngine strictly returns insufficient when minimum days or logs are not met")
    func habitEngineInsufficientDataGuard() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let now = makeDate(day: 9, hour: 15, calendar: calendar)

        // Only 3 active days (below minActiveDays = 5), even with 12 logs
        var sparseLogs: [HydrationLogSample] = []
        for day in 7...9 {
            for idx in 0..<4 {
                sparseLogs.append(HydrationLogSample(
                    timestamp: makeDate(day: day, hour: 9 + idx * 2, calendar: calendar),
                    amountMl: 250
                ))
            }
        }

        let profile = HabitLearningEngine.analyze(logs: sparseLogs, referenceDate: now, calendar: calendar)
        #expect(!profile.hasSufficientData)
        #expect(profile.confidence == .insufficient)
        #expect(profile.confidenceScore == 0.0)
        #expect(profile.activeDaysCount == 3)
        #expect(profile.typicalFirstIntakeMinutesFromMidnight == nil)
        #expect(profile.averageIntervalMinutes == nil)
        #expect(profile.peakHours.isEmpty)
        #expect(profile.emaDailyIntakeMl == nil)
    }

    @Test("HabitLearningEngine learns typical start time, slots, intervals, and weekday/weekend deltas from irregular logs")
    func habitEngineLearnsPatternsFromIrregularLogs() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let reference = makeDate(month: 12, day: 14, hour: 20, calendar: calendar)

        var logs: [HydrationLogSample] = []
        // 10 days (Dec 5..Dec 14) including irregular clusters & weekend difference
        for day in 5...14 {
            let date = makeDate(month: 12, day: day, hour: 8, minute: 30, calendar: calendar)
            let isWeekend = calendar.isDateInWeekend(date)
            // Morning anchor at 08:30
            logs.append(HydrationLogSample(timestamp: date, amountMl: 300))
            // Midday irregular cluster
            logs.append(HydrationLogSample(
                timestamp: makeDate(month: 12, day: day, hour: 13, minute: 0, calendar: calendar),
                amountMl: isWeekend ? 250 : 600
            ))
            // Afternoon intake (larger on weekdays)
            logs.append(HydrationLogSample(
                timestamp: makeDate(month: 12, day: day, hour: 17, minute: 30, calendar: calendar),
                amountMl: isWeekend ? 250 : 700
            ))
        }

        let profile = HabitLearningEngine.analyze(logs: logs, referenceDate: reference, calendar: calendar)
        #expect(profile.hasSufficientData)
        #expect(profile.confidence >= .medium)
        #expect(profile.activeDaysCount == 10)
        #expect(profile.totalLogsCount == 30)
        #expect(profile.typicalFirstIntakeHour == 8)
        #expect(profile.typicalFirstIntakeMinute == 30)
        #expect(profile.peakHours.contains(17))
        #expect(profile.averageIntervalMinutes != nil)
        #expect(profile.weekdayAverageMl == 1600.0)
        #expect(profile.weekendAverageMl == 800.0)
        #expect(profile.weekendDeltaPercent != nil && profile.weekendDeltaPercent! < 0)
        #expect(profile.slotDistribution[.afternoon] ?? 0 > 0)
    }

    // MARK: - 3. GoalPredictionEngine

    @Test("GoalPredictionEngine refuses to predict on insufficient data and detects already-reached goals")
    func predictionEngineGuardsAndAlreadyReached() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let now = makeDate(hour: 10, minute: 10, calendar: calendar)
        let insufficientHabits = HabitProfile.insufficient(activeDaysCount: 1, totalLogsCount: 1)

        // Case A: Single log just 10 minutes ago and no habit profile -> MUST NOT guess
        let recentSingleLog = [
            HydrationLogSample(timestamp: makeDate(hour: 10, minute: 0, calendar: calendar), amountMl: 250)
        ]
        let pace = HydrationPaceEngine.evaluate(
            logs: recentSingleLog, dailyGoalMl: 2000, startHour: 8, endHour: 22, now: now, calendar: calendar
        )
        let insufficientPrediction = GoalPredictionEngine.predict(
            remainingMl: 1750,
            todayLogs: recentSingleLog,
            habitProfile: insufficientHabits,
            paceEvaluation: pace,
            now: now,
            calendar: calendar
        )
        #expect(insufficientPrediction.status == .insufficientData)
        #expect(insufficientPrediction.predictedCompletionDate == nil)
        #expect(insufficientPrediction.reliability == .insufficient)

        // Case B: Goal already reached (>= dailyGoalMl)
        let reachedPace = HydrationPaceEngine.evaluate(
            dailyGoalMl: 2000, startHour: 8, endHour: 22, now: now, actualIntakeMl: 2100, calendar: calendar
        )
        let reachedPrediction = GoalPredictionEngine.predict(
            remainingMl: 0,
            todayLogs: recentSingleLog,
            habitProfile: insufficientHabits,
            paceEvaluation: reachedPace,
            now: now,
            calendar: calendar
        )
        #expect(reachedPrediction.status == .goalAlreadyReached)
        #expect(reachedPrediction.predictedCompletionDate == nil)
        #expect(reachedPrediction.estimatedRemainingMinutes == 0)
    }

    @Test("GoalPredictionEngine predicts realistic completion inside active window and respects window boundary")
    func predictionEngineValidForecastAndWindowBoundary() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let now = makeDate(hour: 14, minute: 0, calendar: calendar)
        let insufficientHabits = HabitProfile.insufficient(activeDaysCount: 0, totalLogsCount: 0)

        // 4 logs across 6 hours (08:00..14:00) totaling 1200 ml -> 200 ml/h, remaining 800 ml -> ~4h -> 18:00 (inside 08..22!)
        let steadyLogs = [
            HydrationLogSample(timestamp: makeDate(hour: 8, calendar: calendar), amountMl: 300),
            HydrationLogSample(timestamp: makeDate(hour: 10, calendar: calendar), amountMl: 300),
            HydrationLogSample(timestamp: makeDate(hour: 12, calendar: calendar), amountMl: 300),
            HydrationLogSample(timestamp: makeDate(hour: 13, minute: 30, calendar: calendar), amountMl: 300)
        ]
        let pace = HydrationPaceEngine.evaluate(
            logs: steadyLogs, dailyGoalMl: 2000, startHour: 8, endHour: 22, now: now, calendar: calendar
        )

        let validPrediction = GoalPredictionEngine.predict(
            remainingMl: 800,
            todayLogs: steadyLogs,
            habitProfile: insufficientHabits,
            paceEvaluation: pace,
            now: now,
            calendar: calendar
        )
        #expect(validPrediction.status == .predicted)
        #expect(validPrediction.predictedCompletionDate != nil)
        #expect(validPrediction.predictedCompletionDate! <= pace.activeWindowEnd)

        // After active window closes (23:00), returns .outsideActiveWindow with nil predicted date
        let lateNow = makeDate(hour: 23, minute: 0, calendar: calendar)
        let latePace = HydrationPaceEngine.evaluate(
            logs: steadyLogs, dailyGoalMl: 2000, startHour: 8, endHour: 22, now: lateNow, calendar: calendar
        )
        let latePrediction = GoalPredictionEngine.predict(
            remainingMl: 800,
            todayLogs: steadyLogs,
            habitProfile: insufficientHabits,
            paceEvaluation: latePace,
            now: lateNow,
            calendar: calendar
        )
        #expect(latePrediction.status == .outsideActiveWindow)
        #expect(latePrediction.predictedCompletionDate == nil)
    }

    // MARK: - 4. StatisticsEngine

    @Test("StatisticsEngine distinguishes no-data days from below-goal days and computes streaks and period deltas")
    func statisticsEngineNoDataVsBelowGoalAndStreaks() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let today = makeDate(month: 12, day: 10, hour: 12, calendar: calendar)

        func day(_ offset: Int, hour: Int = 10) -> Date {
            let d = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))!
            return calendar.date(byAdding: .hour, value: hour, to: d)!
        }

        // Last 7 days (-6...0):
        // -6: noData
        // -5: 2000 (goalMet) -> streak 1
        // -4: 2200 (goalMet) -> streak 2
        // -3: 1000 (belowGoal) -> breaks streak
        // -2: noData
        // -1: 2500 (goalMet) -> current streak 1
        //  0: 2100 (goalMet) -> current streak 2, best streak 2
        // Prior 7d (-13...-7):
        // -10: 1000 (belowGoal)
        let logs = [
            HydrationLogSample(timestamp: day(-10), amountMl: 1000),
            HydrationLogSample(timestamp: day(-5), amountMl: 2000),
            HydrationLogSample(timestamp: day(-4), amountMl: 2200),
            HydrationLogSample(timestamp: day(-3), amountMl: 1000),
            HydrationLogSample(timestamp: day(-1), amountMl: 2500),
            HydrationLogSample(timestamp: day(0), amountMl: 2100)
        ]

        let summary = StatisticsEngine.summarize(
            logs: logs,
            dailyGoalMl: 2000,
            referenceDate: today,
            calendar: calendar
        )

        #expect(summary.last7Days.count == 7)
        #expect(summary.last7Days[0].status == .noData)
        #expect(summary.last7Days[1].status == .goalMet)
        #expect(summary.last7Days[3].status == .belowGoal)
        #expect(summary.last7Days[4].status == .noData)

        #expect(summary.daysWithDataCount == 5)
        #expect(summary.daysGoalMetCount == 4)
        #expect(summary.daysBelowGoalCount == 1)
        #expect(summary.daysWithoutDataCount == 2)

        // Compliance is 4/5 active days = 80%, NOT 4/7!
        #expect(abs(summary.compliancePercentage - 80.0) < 0.01)
        // Active average is (2000+2200+1000+2500+2100)/5 = 1960 ml
        #expect(abs(summary.averageMlPerActiveDay - 1960.0) < 0.01)
        #expect(summary.currentStreakDays == 2)
        #expect(summary.bestStreakDays == 2)

        // Weekly comparison: current active avg 1960 vs previous active avg 1000 -> +96%
        #expect(abs((summary.weeklyComparison.deltaPercent ?? 0) - 96.0) < 0.1)
    }

    // MARK: - 5. Spanish Localization for Phase 2

    @Test("Phase 2 intelligence strings localize cleanly to Spanish")
    func phase2SpanishLocalization() {
        #expect(PaceStatus.ahead.localizedTitle(locale: spanish) == "Adelantado")
        #expect(PaceStatus.onTrack.localizedTitle(locale: spanish) == "En ritmo")
        #expect(PaceStatus.slightlyBehind.localizedTitle(locale: spanish) == "Ligeramente retrasado")
        #expect(PaceStatus.behind.localizedTitle(locale: spanish) == "Retrasado")

        #expect(DayCompletionStatus.noData.localizedTitle(locale: spanish) == "Sin datos")
        #expect(DayCompletionStatus.belowGoal.localizedTitle(locale: spanish) == "Bajo objetivo")
        #expect(DayCompletionStatus.goalMet.localizedTitle(locale: spanish) == "Objetivo cumplido")

        #expect(IntelligenceConfidence.insufficient.localizedLabel(locale: spanish) == "Datos insuficientes")
        #expect(L10n.string("Hydration Pace", locale: spanish) == "Ritmo de hidratación")
        #expect(L10n.string("Best Streak", locale: spanish) == "Mejor racha")
        #expect(L10n.string("Compliance", locale: spanish) == "Cumplimiento")
        #expect(L10n.string("\(5) days", locale: spanish) == "5 días")
        #expect(L10n.string("\(1) days", locale: spanish) == "1 día")
    }

    // MARK: - 6. Phase 4 Extensions (12 Months & Calendar Month Grid)

    @Test("StatisticsEngine computes 12-month aggregation and yearly comparison cleanly")
    func statisticsEngineLast12MonthsAndYearlyComparison() {
        let calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        let today = makeDate(year: 2026, month: 12, day: 15, hour: 12, calendar: calendar)

        // Current 12m window: 2026-01 .. 2026-12
        // Previous 12m window: 2025-01 .. 2025-12
        let dec2026Day10 = makeDate(year: 2026, month: 12, day: 10, hour: 10, calendar: calendar)
        let nov2026Day05 = makeDate(year: 2026, month: 11, day: 5, hour: 10, calendar: calendar)
        let nov2026Day06 = makeDate(year: 2026, month: 11, day: 6, hour: 10, calendar: calendar)
        let oct2025Day01 = makeDate(year: 2025, month: 10, day: 1, hour: 10, calendar: calendar)

        let logs = [
            HydrationLogSample(timestamp: dec2026Day10, amountMl: 2200),
            HydrationLogSample(timestamp: nov2026Day05, amountMl: 1800),
            HydrationLogSample(timestamp: nov2026Day06, amountMl: 2200),
            HydrationLogSample(timestamp: oct2025Day01, amountMl: 1000)
        ]

        let summary = StatisticsEngine.summarize(
            logs: logs,
            dailyGoalMl: 2000,
            referenceDate: today,
            calendar: calendar
        )

        #expect(summary.last12Months.count == 12)
        // First month should be Jan 2026, last month Dec 2026
        let firstComponents = calendar.dateComponents([.year, .month], from: summary.last12Months.first!.monthStart)
        let lastComponents = calendar.dateComponents([.year, .month], from: summary.last12Months.last!.monthStart)
        #expect(firstComponents.year == 2026 && firstComponents.month == 1)
        #expect(lastComponents.year == 2026 && lastComponents.month == 12)

        let novStats = summary.last12Months[10]
        #expect(novStats.activeDaysCount == 2)
        #expect(novStats.daysGoalMetCount == 1)
        #expect(abs(novStats.averageMlPerActiveDay - 2000.0) < 0.01)
        #expect(novStats.status == .goalMet)

        let octStats = summary.last12Months[9]
        #expect(octStats.status == .noData)

        // Current 12m active avg: (2200 + 1800 + 2200) / 3 = 2066.67 vs prev 12m avg: 1000 -> +106.67%
        #expect(summary.yearlyComparison.currentActiveDaysCount == 3)
        #expect(summary.yearlyComparison.previousActiveDaysCount == 1)
        #expect(abs((summary.yearlyComparison.deltaPercent ?? 0) - 106.67) < 0.2)
    }

    @Test("StatisticsEngine calendarMonthGrid produces full 7-column weeks with accurate statuses")
    func statisticsEngineCalendarMonthGrid() {
        var calendar = makeCalendar(timeZoneID: "Europe/Madrid")
        calendar.firstWeekday = 2 // Monday

        let dec2026Mid = makeDate(year: 2026, month: 12, day: 10, hour: 12, calendar: calendar)
        let day1 = makeDate(year: 2026, month: 12, day: 1, hour: 9, calendar: calendar)
        let day5 = makeDate(year: 2026, month: 12, day: 5, hour: 9, calendar: calendar)

        let logs = [
            HydrationLogSample(timestamp: day1, amountMl: 2100),
            HydrationLogSample(timestamp: day5, amountMl: 1200)
        ]

        let cells = StatisticsEngine.calendarMonthGrid(
            for: dec2026Mid,
            logs: logs,
            dailyGoalMl: 2000,
            referenceDate: dec2026Mid,
            calendar: calendar
        )

        #expect(cells.count % 7 == 0)
        let inMonthCells = cells.filter(\.isCurrentMonth)
        #expect(inMonthCells.count == 31)

        let cell1 = inMonthCells.first { $0.dayNumber == 1 }
        #expect(cell1?.status == .goalMet)
        #expect(cell1?.logCount == 1)

        let cell5 = inMonthCells.first { $0.dayNumber == 5 }
        #expect(cell5?.status == .belowGoal)
        #expect(abs((cell5?.totalMl ?? 0) - 1200.0) < 0.01)

        let cell10 = inMonthCells.first { $0.dayNumber == 10 }
        #expect(cell10?.isToday == true)
        #expect(cell10?.status == .noData)
    }
}
