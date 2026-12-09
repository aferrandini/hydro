import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("SwiftData CRUD & Persistence Tests", .serialized)
@MainActor
struct SwiftDataCRUDTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        let schema = Schema([WaterLog.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        self.container = container
        self.context = container.mainContext
    }

    @Test("Insert WaterLog entity into SwiftData context")
    func insertWaterLog() throws {
        let log = WaterLog(amountMl: 500, containerType: "Bottle")
        context.insert(log)
        try context.save()

        let descriptor = FetchDescriptor<WaterLog>()
        let fetchedLogs = try context.fetch(descriptor)

        #expect(fetchedLogs.count == 1)
        #expect(fetchedLogs.first?.amountMl == 500)
        #expect(fetchedLogs.first?.containerType == "Bottle")
    }

    @Test("Delete single WaterLog entry from context")
    func deleteWaterLog() throws {
        let log1 = WaterLog(amountMl: 250, containerType: "Glass")
        let log2 = WaterLog(amountMl: 750, containerType: "Flask")

        context.insert(log1)
        context.insert(log2)
        try context.save()

        var fetchedLogs = try context.fetch(FetchDescriptor<WaterLog>())
        #expect(fetchedLogs.count == 2)

        context.delete(log1)
        try context.save()

        fetchedLogs = try context.fetch(FetchDescriptor<WaterLog>())
        #expect(fetchedLogs.count == 1)
        #expect(fetchedLogs.first?.amountMl == 750)
        #expect(fetchedLogs.first?.containerType == "Flask")
    }

    @Test("Clear all WaterLog entries simulates Reset Data feature")
    func clearAllWaterLogs() throws {
        for i in 1...5 {
            let log = WaterLog(amountMl: Double(i * 100))
            context.insert(log)
        }
        try context.save()

        var fetchedLogs = try context.fetch(FetchDescriptor<WaterLog>())
        #expect(fetchedLogs.count == 5)

        for log in fetchedLogs {
            context.delete(log)
        }
        try context.save()

        fetchedLogs = try context.fetch(FetchDescriptor<WaterLog>())
        #expect(fetchedLogs.count == 0)
    }

    @Test("Fetch water logs sorted chronologically by timestamp")
    func fetchSortedByTimestamp() throws {
        let now = Date()
        let logOld = WaterLog(timestamp: now.addingTimeInterval(-3600), amountMl: 250)
        let logNew = WaterLog(timestamp: now, amountMl: 500)

        context.insert(logOld)
        context.insert(logNew)
        try context.save()

        let descriptor = FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        let sortedLogs = try context.fetch(descriptor)

        #expect(sortedLogs.count == 2)
        #expect(sortedLogs[0].amountMl == 500)
        #expect(sortedLogs[1].amountMl == 250)
    }

    @Test("Filter entries using Predicate for today's intake window")
    func filterEntriesByDatePredicate() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!

        let logToday1 = WaterLog(timestamp: today.addingTimeInterval(100), amountMl: 250)
        let logToday2 = WaterLog(timestamp: today.addingTimeInterval(500), amountMl: 500)
        let logYesterday = WaterLog(timestamp: yesterday.addingTimeInterval(100), amountMl: 750)

        context.insert(logToday1)
        context.insert(logToday2)
        context.insert(logYesterday)
        try context.save()

        let allLogs = try context.fetch(FetchDescriptor<WaterLog>())
        #expect(allLogs.count == 3)

        let todayLogs = allLogs.filter { $0.timestamp >= today }
        #expect(todayLogs.count == 2)
        let todayTotal = todayLogs.reduce(0.0) { $0 + $1.amountMl }
        #expect(todayTotal == 750.0)
    }
}
