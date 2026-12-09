import Testing
import Foundation
import SwiftData
@testable import Hydro

@Suite("Phase 7 DST, Midnight Rollover & Restart Persistence Tests")
struct Phase7EdgeCaseTests {

    private func makeMadridCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.locale = Locale(identifier: "es_ES")
        return calendar
    }

    private func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "com.ferrandini.hydro.phase7.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    // MARK: - 1. DST Transitions (23h Spring-Forward & 25h Fall-Back)

    @Test("DST spring-forward (23h) and fall-back (25h) preserve exact wall-clock active windows and pause-until resume hours")
    @MainActor
    func dstSpringForwardAndFallBackWallClockHours() async throws {
        let calendar = makeMadridCalendar()
        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Spring-forward day in Europe/Madrid: Sunday 2026-03-29 (02:00 -> 03:00, 23-hour day)
        let springMidday = makeDate(year: 2026, month: 3, day: 29, hour: 15, minute: 0, calendar: calendar)
        let springWindow = HydrationPaceEngine.activeWindow(
            for: springMidday,
            startHour: 8,
            endHour: 22,
            calendar: calendar
        )
        #expect(calendar.component(.hour, from: springWindow.start) == 8)
        #expect(calendar.component(.hour, from: springWindow.end) == 22)

        let springFullDayWindow = HydrationPaceEngine.activeWindow(
            for: springMidday,
            startHour: 8,
            endHour: 8,
            calendar: calendar
        )
        #expect(calendar.component(.day, from: springFullDayWindow.end) == 30)
        #expect(calendar.component(.hour, from: springFullDayWindow.end) == 8)

        let springPace = HydrationPaceEngine.evaluate(
            logs: [HydrationLogSample(timestamp: makeDate(year: 2026, month: 3, day: 29, hour: 10, calendar: calendar), amountMl: 1000)],
            dailyGoalMl: 2000,
            startHour: 8,
            endHour: 22,
            now: springMidday,
            calendar: calendar
        )
        // Actual elapsed on spring-forward 08:00..15:00 is 7h out of 14h -> 1000 ml expected
        #expect(abs(springPace.expectedMl - 1000.0) < 0.01)
        #expect(springPace.status == .onTrack)

        // Fall-back day in Europe/Madrid: Sunday 2026-10-25 (03:00 -> 02:00, 25-hour day)
        let fallMidday = makeDate(year: 2026, month: 10, day: 25, hour: 15, minute: 0, calendar: calendar)
        let fallWindow = HydrationPaceEngine.activeWindow(
            for: fallMidday,
            startHour: 8,
            endHour: 22,
            calendar: calendar
        )
        #expect(calendar.component(.hour, from: fallWindow.start) == 8)
        #expect(calendar.component(.hour, from: fallWindow.end) == 22)

        // ReminderNotificationManager.pauseForToday across BOTH DST transitions must resume at exact 08:00
        let mockCenter = MockNotificationCenterClient()
        let manager = ReminderNotificationManager(client: mockCenter, defaults: defaults)
        var config = ReminderConfiguration.default
        config.isEnabled = true
        config.startHour = 8
        config.endHour = 22
        ReminderPreferencesStore.save(config, to: defaults)

        let eveSpring = makeDate(year: 2026, month: 3, day: 28, hour: 21, minute: 0, calendar: calendar)
        await manager.pauseForToday(now: eveSpring, calendar: calendar)
        let springResume = try #require(ReminderPreferencesStore.load(from: defaults).pausedUntil)
        #expect(calendar.component(.day, from: springResume) == 29)
        #expect(calendar.component(.hour, from: springResume) == 8)
        #expect(calendar.component(.minute, from: springResume) == 0)

        let eveFall = makeDate(year: 2026, month: 10, day: 24, hour: 21, minute: 0, calendar: calendar)
        await manager.pauseForToday(now: eveFall, calendar: calendar)
        let fallResume = try #require(ReminderPreferencesStore.load(from: defaults).pausedUntil)
        #expect(calendar.component(.day, from: fallResume) == 25)
        #expect(calendar.component(.hour, from: fallResume) == 8)
        #expect(calendar.component(.minute, from: fallResume) == 0)
    }

    @Test("StatisticsEngine and ReminderEngine handle 23h and 25h DST days without skipping or duplicating days")
    func dstStatisticsAndReminderEngineContinuity() {
        let calendar = makeMadridCalendar()
        let springMorning = makeDate(year: 2026, month: 3, day: 29, hour: 1, minute: 30, calendar: calendar)

        var config = ReminderConfiguration.default
        config.isEnabled = true
        config.mode = .manual
        config.startHour = 0
        config.endHour = 23

        let emptyProfile = HabitLearningEngine.analyze(logs: [], referenceDate: springMorning, calendar: calendar)
        let springPlan = ReminderEngine.evaluate(
            configuration: config,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyProfile,
            dispatchedDatesToday: [],
            now: springMorning,
            calendar: calendar
        )
        #expect(!springPlan.scheduledReminders.isEmpty)
        // 02:00 does not exist in Madrid on 2026-03-29; scheduled hours should stay valid (>= 03:00)
        #expect(springPlan.scheduledReminders.allSatisfy { calendar.component(.hour, from: $0.fireDate) >= 3 })

        // Statistics across fall-back day (2026-10-25) keeps 7 consecutive days cleanly
        let oct25 = makeDate(year: 2026, month: 10, day: 25, hour: 20, calendar: calendar)
        let oct24 = makeDate(year: 2026, month: 10, day: 24, hour: 18, calendar: calendar)
        let summary = StatisticsEngine.summarize(
            logs: [
                HydrationLogSample(timestamp: oct24, amountMl: 2000),
                HydrationLogSample(timestamp: oct25, amountMl: 1500)
            ],
            dailyGoalMl: 2000,
            referenceDate: oct25,
            calendar: calendar
        )
        #expect(summary.last7Days.count == 7)
        #expect(summary.last7Days[5].totalMl == 2000)
        #expect(summary.last7Days[5].status == .goalMet)
        #expect(summary.last7Days[6].totalMl == 1500)
        #expect(summary.last7Days[6].status == .belowGoal)
    }

    // MARK: - 2. Midnight Day Rollover (23:59 -> 00:01)

    @Test("Midnight rollover resets today totals, widget snapshot, and daily reminder caps cleanly across 23:59 -> 00:01")
    @MainActor
    func midnightDayRolloverConsistency() throws {
        let calendar = makeMadridCalendar()
        let container = try HydroModelContainerFactory.makeContainer(inMemory: true)
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            _ = container
            defaults.removePersistentDomain(forName: suite)
        }

        let service = HydrationService(
            modelContext: container.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults
        )

        let beforeMidnight = makeDate(year: 2026, month: 12, day: 9, hour: 23, minute: 59, calendar: calendar)
        let afterMidnight = makeDate(year: 2026, month: 12, day: 10, hour: 0, minute: 1, calendar: calendar)

        try service.addLog(
            amountMl: 1500,
            containerType: "Flask",
            timestamp: makeDate(year: 2026, month: 12, day: 9, hour: 21, minute: 0, calendar: calendar)
        )

        #expect(service.dailyTotal(for: beforeMidnight, calendar: calendar) == 1500)
        #expect(service.dailyTotal(for: afterMidnight, calendar: calendar) == 0)
        #expect(service.logs(on: afterMidnight, calendar: calendar).isEmpty)

        let snapshotBefore = service.buildWidgetSnapshot(dailyGoalMl: 2000, referenceDate: beforeMidnight, calendar: calendar)
        #expect(snapshotBefore.effectiveTotalMl(referenceDate: beforeMidnight, calendar: calendar) == 1500)
        #expect(snapshotBefore.effectiveTotalMl(referenceDate: afterMidnight, calendar: calendar) == 0)
        #expect(snapshotBefore.effectiveRecentLogs(referenceDate: afterMidnight, calendar: calendar).isEmpty)

        // Daily notification cap on Dec 9 must NOT carry over to Dec 10 at 00:01
        var config = ReminderConfiguration.default
        config.isEnabled = true
        config.mode = .manual
        config.startHour = 0
        config.endHour = 23
        config.maxDailyNotifications = 2
        let dec9Dispatches = [
            makeDate(year: 2026, month: 12, day: 9, hour: 10, calendar: calendar),
            makeDate(year: 2026, month: 12, day: 9, hour: 12, calendar: calendar)
        ]
        let emptyAfterMidnightProfile = HabitLearningEngine.analyze(logs: [], referenceDate: afterMidnight, calendar: calendar)
        let planAfterMidnight = ReminderEngine.evaluate(
            configuration: config,
            authorization: .authorized,
            todayLogs: [],
            dailyGoalMl: 2000,
            habitProfile: emptyAfterMidnightProfile,
            dispatchedDatesToday: dec9Dispatches,
            now: afterMidnight,
            calendar: calendar
        )
        #expect(planAfterMidnight.skipReason == nil)
        #expect(planAfterMidnight.scheduledReminders.count == 2)
    }

    // MARK: - 3. Disk Persistence Across Simulated App Restart

    @Test("Logs, containers, reminder config, Watch pending queue, and HealthKit ledger survive full container & service reinitialization")
    @MainActor
    func fullPersistenceAcrossSimulatedAppRestart() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("hydro-restart-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        let storeURL = tempDir.appendingPathComponent("Hydro.store")

        let (defaults, suite) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let logID = UUID()
        let externalID = UUID()
        let fixedTimestamp = Date(timeIntervalSince1970: 1_796_640_000)

        // Session 1: persist SwiftData + UserDefaults state, then tear down all instances
        do {
            let container = try HydroModelContainerFactory.makeContainer(url: storeURL, inMemory: false)
            let service = HydrationService(
                modelContext: container.mainContext,
                watchSyncManager: nil,
                defaults: defaults,
                widgetDefaults: defaults
            )
            service.seedDefaultContainersIfNeeded()
            _ = try service.createContainer(name: "Office Carafe", amountMl: 900, icon: "mug.fill", colorHex: "#0099FF")
            let log = try service.addLog(id: logID, amountMl: 900, containerType: "Office Carafe", timestamp: fixedTimestamp)

            var reminderConfig = ReminderConfiguration.default
            reminderConfig.isEnabled = true
            reminderConfig.startHour = 22
            reminderConfig.endHour = 6
            reminderConfig.mode = .smart
            ReminderPreferencesStore.save(reminderConfig, to: defaults)

            let watchManager = WatchSyncManager(userDefaults: defaults)
            watchManager.syncAddedLog(log)
            #expect(watchManager.pendingOperationsCount == 1)

            let mockHK = MockHealthKitClient(
                isAvailable: true,
                summary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .authorized, readStatus: .authorized)
            )
            mockHK.samples = [
                HealthKitSampleRecord(id: externalID, amountMl: 300, startDate: fixedTimestamp, sourceBundleIdentifier: "com.other.app")
            ]
            let hkService = HealthKitService(client: mockHK, defaults: defaults)
            hkService.configure(modelContainer: container, hydrationService: service)
            hkService.isHealthKitEnabled = true
            await hkService.syncNow(referenceDate: fixedTimestamp)
        }

        // Session 2: reopen fresh container & fresh services from disk
        let reopenedContainer = try HydroModelContainerFactory.makeContainer(url: storeURL, inMemory: false)
        defer { _ = reopenedContainer }

        let reopenedService = HydrationService(
            modelContext: reopenedContainer.mainContext,
            watchSyncManager: nil,
            defaults: defaults,
            widgetDefaults: defaults
        )
        let persistedLogs = try reopenedContainer.mainContext.fetch(FetchDescriptor<WaterLog>(sortBy: [SortDescriptor(\.timestamp)]))
        #expect(persistedLogs.count == 2)
        #expect(persistedLogs.contains { $0.id == logID && $0.amountMl == 900 })
        #expect(persistedLogs.contains { $0.id == externalID && $0.source == IntakeSource.healthKitExternal.rawValue })

        let persistedContainers = reopenedService.fetchContainers(activeOnly: false)
        #expect(persistedContainers.count == 5)
        #expect(persistedContainers.contains { $0.name == "Office Carafe" && $0.amountMl == 900 })

        let reloadedConfig = ReminderPreferencesStore.load(from: defaults)
        #expect(reloadedConfig.isEnabled == true)
        #expect(reloadedConfig.startHour == 22 && reloadedConfig.endHour == 6)

        let reopenedWatch = WatchSyncManager(userDefaults: defaults)
        #expect(reopenedWatch.pendingOperationsCount == 1)

        // HealthKit ledger persisted on disk must prevent duplicate export/import after restart
        let secondMockHK = MockHealthKitClient(
            isAvailable: true,
            summary: HealthKitAuthorizationSummary(isAvailable: true, writeStatus: .authorized, readStatus: .authorized)
        )
        secondMockHK.samples = [
            HealthKitSampleRecord(id: externalID, amountMl: 300, startDate: fixedTimestamp, sourceBundleIdentifier: "com.other.app")
        ]
        let reopenedHK = HealthKitService(client: secondMockHK, defaults: defaults)
        reopenedHK.configure(modelContainer: reopenedContainer, hydrationService: reopenedService)
        await reopenedHK.syncNow(referenceDate: fixedTimestamp)
        #expect(secondMockHK.savedCalls.isEmpty)
        let postSyncLogs = try reopenedContainer.mainContext.fetch(FetchDescriptor<WaterLog>())
        #expect(postSyncLogs.count == 2)
    }
}
