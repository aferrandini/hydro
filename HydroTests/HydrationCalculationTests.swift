import Testing
import Foundation
@testable import Hydro

@Suite("Daily Goal & Hydration Calculations")
struct HydrationCalculationTests {

    @Test("Daily intake aggregation calculates accurate total and progress")
    func dailyGoalCalculation() {
        let goal: Double = 2000.0

        let logs = [
            WaterLog(amountMl: 250),
            WaterLog(amountMl: 500),
            WaterLog(amountMl: 750)
        ]

        let total = logs.reduce(0.0) { $0 + $1.amountMl }
        #expect(total == 1500.0)

        let progress = total / goal
        #expect(abs(progress - 0.75) < 0.001)

        let remaining = max(0, goal - total)
        #expect(remaining == 500.0)

        let isGoalMet = total >= goal
        #expect(!isGoalMet)

        let bonusLog = WaterLog(amountMl: 500)
        let newTotal = total + bonusLog.amountMl
        #expect(newTotal == 2000.0)
        #expect(newTotal >= goal)
    }

    @Test("Goal surplus calculation when exceeding target")
    func exceedingDailyGoal() {
        let goal: Double = 2000.0
        let logs = [
            WaterLog(amountMl: 1000),
            WaterLog(amountMl: 1500)
        ]

        let total = logs.reduce(0.0) { $0 + $1.amountMl }
        #expect(total == 2500.0)

        let progress = total / goal
        #expect(abs(progress - 1.25) < 0.001)

        let surplus = total - goal
        #expect(surplus == 500.0)
        #expect(total >= goal)
    }

    @Test("Zero intake produces zero progress and full remaining goal")
    func zeroIntake() {
        let goal: Double = 2000.0
        let logs: [WaterLog] = []

        let total = logs.reduce(0.0) { $0 + $1.amountMl }
        #expect(total == 0.0)

        let progress = total / goal
        #expect(progress == 0.0)

        let remaining = max(0, goal - total)
        #expect(remaining == 2000.0)
        #expect(!(total >= goal))
    }

    @Test("Weekly average intake calculation")
    func weeklyAverageCalculation() {
        let dayTotals: [Double] = [2000, 2500, 1800, 2200, 2100, 1900, 2100]
        let average = dayTotals.reduce(0, +) / Double(dayTotals.count)
        #expect(abs(average - 2085.714) < 0.01)
    }

    @Test("Peak hydration day calculation")
    func peakDayCalculation() {
        let dayTotals: [(day: String, total: Double)] = [
            ("Mon", 1500),
            ("Tue", 2200),
            ("Wed", 2800),
            ("Thu", 1900),
            ("Fri", 2100),
            ("Sat", 2500),
            ("Sun", 1800)
        ]

        let peak = dayTotals.max(by: { $0.total < $1.total })
        #expect(peak?.day == "Wed")
        #expect(peak?.total == 2800.0)
    }
}
