import Testing
import Foundation
@testable import Hydro

@Suite("Date Grouping & Historical Aggregation Tests")
struct DateGroupingTests {

    @Test("Grouping water logs by calendar day")
    func testGroupingLogsByDay() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: today)!

        let logs = [
            WaterLog(timestamp: today.addingTimeInterval(3600), amountMl: 250),
            WaterLog(timestamp: today.addingTimeInterval(7200), amountMl: 500),
            WaterLog(timestamp: yesterday.addingTimeInterval(1800), amountMl: 750),
            WaterLog(timestamp: twoDaysAgo.addingTimeInterval(1000), amountMl: 1000),
            WaterLog(timestamp: twoDaysAgo.addingTimeInterval(2000), amountMl: 500)
        ]

        let grouped = Dictionary(grouping: logs) { log in
            calendar.startOfDay(for: log.timestamp)
        }

        #expect(grouped.count == 3)
        #expect(grouped[today]?.count == 2)
        #expect(grouped[yesterday]?.count == 1)
        #expect(grouped[twoDaysAgo]?.count == 2)

        let todayTotal = grouped[today]?.reduce(0.0) { $0 + $1.amountMl } ?? 0
        #expect(todayTotal == 750.0)

        let yesterdayTotal = grouped[yesterday]?.reduce(0.0) { $0 + $1.amountMl } ?? 0
        #expect(yesterdayTotal == 750.0)

        let twoDaysAgoTotal = grouped[twoDaysAgo]?.reduce(0.0) { $0 + $1.amountMl } ?? 0
        #expect(twoDaysAgoTotal == 1500.0)
    }

    @Test("Chronological sorting of day groups in descending order")
    func testChronologicalSorting() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: today)!

        let logs = [
            WaterLog(timestamp: threeDaysAgo, amountMl: 500),
            WaterLog(timestamp: today, amountMl: 250),
            WaterLog(timestamp: yesterday, amountMl: 750)
        ]

        let grouped = Dictionary(grouping: logs) { log in
            calendar.startOfDay(for: log.timestamp)
        }

        let sortedGroups = grouped
            .map { (date: $0.key, logs: $0.value.sorted(by: { $0.timestamp > $1.timestamp })) }
            .sorted(by: { $0.date > $1.date })

        #expect(sortedGroups.count == 3)
        #expect(sortedGroups[0].date == today)
        #expect(sortedGroups[1].date == yesterday)
        #expect(sortedGroups[2].date == threeDaysAgo)
    }

    @Test("7-day window binning fills missing days with zero intake")
    func testSevenDayBinning() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)

        var logs: [WaterLog] = []
        // Today: 1000 ml
        logs.append(WaterLog(timestamp: today.addingTimeInterval(3600), amountMl: 500))
        logs.append(WaterLog(timestamp: today.addingTimeInterval(7200), amountMl: 500))

        // 3 days ago: 750 ml
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: today)!
        logs.append(WaterLog(timestamp: threeDaysAgo.addingTimeInterval(1000), amountMl: 750))

        let bins: [(date: Date, totalMl: Double)] = (0..<7).reversed().map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today)!
            let start = calendar.startOfDay(for: date)
            let end = calendar.date(byAdding: .day, value: 1, to: start)!

            let dayTotal = logs
                .filter { $0.timestamp >= start && $0.timestamp < end }
                .reduce(0.0) { $0 + $1.amountMl }

            return (date: start, totalMl: dayTotal)
        }

        #expect(bins.count == 7)
        #expect(bins.last?.totalMl == 1000.0) // Today
        #expect(bins[3].totalMl == 750.0)     // 3 days ago
        #expect(bins[5].totalMl == 0.0)       // Yesterday was 0
        #expect(bins[4].totalMl == 0.0)       // 2 days ago was 0
    }
}
