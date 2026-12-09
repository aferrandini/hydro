import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("HydrationService & Calculator Tests", .serialized)
@MainActor
struct HydrationServiceTests {
    private func makeService() throws -> (ModelContainer, HydrationService, UserDefaults, String) {
        let suiteName = "hydro.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(2000.0, forKey: "dailyGoalMl")
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let service = HydrationService(
            modelContext: container.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults,
            reloadWidgetsHandler: {}
        )
        return (container, service, defaults, suiteName)
    }

    @Test("addLog persists WaterLog with source, prevents invalid amounts and duplicate UUIDs, and updates widget snapshot")
    func addLogValidationAndWidgetSync() throws {
        let (container, service, defaults, suiteName) = try makeService()
        defer { _ = container; defaults.removePersistentDomain(forName: suiteName) }

        #expect(throws: HydrationValidationError.amountTooSmall) {
            try service.addLog(amountMl: 0, containerType: "Glass")
        }
        #expect(throws: HydrationValidationError.amountTooSmall) {
            try service.addLog(amountMl: -150, containerType: "Glass")
        }
        #expect(throws: HydrationValidationError.amountTooLarge(maxMl: 5000)) {
            try service.addLog(amountMl: 5001, containerType: "Glass")
        }
        #expect(throws: HydrationValidationError.nonFiniteAmount) {
            try service.addLog(amountMl: .nan, containerType: "Glass")
        }

        let fixedID = UUID()
        let added = try service.addLog(
            id: fixedID,
            amountMl: 500,
            containerType: "Bottle",
            source: .iosQuickAdd
        )

        #expect(added.id == fixedID)
        #expect(added.amountMl == 500)
        #expect(added.source == IntakeSource.iosQuickAdd.rawValue)
        #expect(service.todayTotal() == 500)
        #expect(service.canUndoLastLog)

        let snapshot = HydroWidgetStore.loadSnapshot(userDefaults: defaults)
        #expect(snapshot.todayTotalMl == 500)
        #expect(snapshot.dailyGoalMl == 2000)

        #expect(throws: HydrationValidationError.duplicateLogID(fixedID)) {
            try service.addLog(id: fixedID, amountMl: 250, containerType: "Glass")
        }
    }

    @Test("updateLog edits amount, timestamp, container, and sets updatedAt and source")
    func updateLogFlow() throws {
        let (container, service, defaults, suiteName) = try makeService()
        defer { _ = container; defaults.removePersistentDomain(forName: suiteName) }

        let original = try service.addLog(amountMl: 250, containerType: "Glass", source: .iosQuickAdd)
        let newDate = Date.now.addingTimeInterval(-3600)

        try service.updateLog(
            original,
            amountMl: 750,
            timestamp: newDate,
            containerType: "Flask",
            source: .iosEdit
        )

        #expect(original.amountMl == 750)
        #expect(original.timestamp == newDate)
        #expect(original.containerType == "Flask")
        #expect(original.source == IntakeSource.iosEdit.rawValue)
        #expect(original.updatedAt != nil)
        #expect(service.todayTotal() == 750)
        #expect(HydroWidgetStore.loadSnapshot(userDefaults: defaults).todayTotalMl == 750)
    }

    @Test("deleteLog and deleteLogs remove records and refresh widget snapshot")
    func deleteLogUpdatesWidgetSnapshot() throws {
        let (container, service, defaults, suiteName) = try makeService()
        defer { _ = container; defaults.removePersistentDomain(forName: suiteName) }

        let log1 = try service.addLog(amountMl: 250, containerType: "Glass")
        let log2 = try service.addLog(amountMl: 500, containerType: "Bottle")
        #expect(service.todayTotal() == 750)

        try service.deleteLog(log1)
        #expect(service.todayTotal() == 500)
        #expect(HydroWidgetStore.loadSnapshot(userDefaults: defaults).todayTotalMl == 500)

        try service.deleteLogs([log2])
        #expect(service.todayTotal() == 0)
        #expect(HydroWidgetStore.loadSnapshot(userDefaults: defaults).todayTotalMl == 0)
    }

    @Test("undoLastLog reverts untouched log and strictly refuses if log was modified")
    func undoLastLogAndModifiedGuard() throws {
        let (container, service, defaults, suiteName) = try makeService()
        defer { _ = container; defaults.removePersistentDomain(forName: suiteName) }

        let first = try service.addLog(amountMl: 250, containerType: "Glass")
        let second = try service.addLog(amountMl: 500, containerType: "Bottle")
        #expect(service.todayTotal() == 750)
        #expect(service.canUndoLastLog)

        // Undo removes only the last added log
        let didUndo = try service.undoLastLog()
        #expect(didUndo)
        #expect(!service.canUndoLastLog)
        #expect(service.todayTotal() == 250)
        #expect(service.logs(on: .now).map(\.id) == [first.id])

        // Adding another log then modifying it via updateLog invalidates undo
        let third = try service.addLog(amountMl: 350, containerType: "Mug")
        #expect(service.canUndoLastLog)
        try service.updateLog(third, amountMl: 400, timestamp: third.timestamp, containerType: "Mug")
        #expect(!service.canUndoLastLog)
        #expect(try service.undoLastLog() == false)
        #expect(service.todayTotal() == 650)

        // Direct external/model mutation without updateLog is ALSO caught by snapshot checksum guard
        let fourth = try service.addLog(amountMl: 250, containerType: "Glass")
        #expect(service.canUndoLastLog)
        fourth.amountMl = 999
        let refused = try service.undoLastLog()
        #expect(!refused)
        #expect(!service.canUndoLastLog)
        #expect(service.logs(on: .now).contains(where: { $0.id == fourth.id }))
        _ = second
    }

    @Test("Container CRUD seeds 4 defaults, creates, updates, toggles active, reorders, and deletes")
    func containerManagementCRUD() throws {
        let (container, service, defaults, suiteName) = try makeService()
        defer { _ = container; defaults.removePersistentDomain(forName: suiteName) }

        // Idempotent default seeding
        let seeded = service.seedDefaultContainersIfNeeded()
        #expect(seeded.count == 4)
        #expect(seeded.map(\.presetKey) == ["Glass", "Bottle", "Flask", "Mug"])
        #expect(seeded.map(\.amountMl) == [250, 500, 750, 350])

        let reseeded = service.seedDefaultContainersIfNeeded()
        #expect(reseeded.count == 4)

        // Create custom container
        let thermos = try service.createContainer(
            name: "Gym Shaker",
            amountMl: 600,
            icon: "waterbottle.fill",
            colorHex: "#5856D6"
        )
        #expect(service.fetchContainers().count == 5)
        #expect(thermos.sortOrder == 4)

        // Update & toggle active
        try service.updateContainer(
            thermos,
            name: "Big Shaker",
            amountMl: 800,
            icon: "flask.fill",
            colorHex: "#FF9500",
            isActive: false
        )
        #expect(thermos.name == "Big Shaker")
        #expect(thermos.amountMl == 800)
        #expect(service.fetchContainers(activeOnly: true).count == 4)

        // Reorder
        var all = service.fetchContainers()
        let moved = all.removeLast()
        all.insert(moved, at: 0)
        try service.reorderContainers(all)
        #expect(service.fetchContainers().first?.id == moved.id)
        #expect(service.fetchContainers().first?.sortOrder == 0)

        // Delete
        try service.deleteContainer(moved)
        #expect(service.fetchContainers().count == 4)
    }

    @Test("HydrationCalculator computes totals, progress, remaining ml, weekly summary, and day grouping")
    func hydrationCalculatorMetrics() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!

        let logs = [
            WaterLog(timestamp: today.addingTimeInterval(3600), amountMl: 1000, containerType: "Bottle"),
            WaterLog(timestamp: today.addingTimeInterval(7200), amountMl: 500, containerType: "Bottle"),
            WaterLog(timestamp: yesterday.addingTimeInterval(3600), amountMl: 2200, containerType: "Flask")
        ]

        let todayTotal = HydrationCalculator.totalIntake(in: logs, on: today, calendar: calendar)
        #expect(todayTotal == 1500)
        #expect(HydrationCalculator.percentage(totalMl: todayTotal, goalMl: 2000) == 75)
        #expect(HydrationCalculator.remainingMl(totalMl: todayTotal, goalMl: 2000) == 500)
        #expect(!HydrationCalculator.isGoalMet(totalMl: todayTotal, goalMl: 2000))

        let summary = HydrationCalculator.weeklySummary(logs: logs, goalMl: 2000, referenceDate: today, calendar: calendar)
        #expect(summary.days.count == 7)
        #expect(summary.daysGoalMetCount == 1)
        #expect(summary.peakDay?.totalMl == 2200)

        let grouped = HydrationCalculator.groupedLogsByDay(logs, calendar: calendar)
        #expect(grouped.count == 2)
        #expect(grouped[0].date == today)
        #expect(grouped[1].date == yesterday)
    }
}
