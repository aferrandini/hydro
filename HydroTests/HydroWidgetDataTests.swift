import Testing
import Foundation
@testable import Hydro

@Suite("Widget Snapshot & Shared Store Tests")
struct HydroWidgetDataTests {

    @Test("Snapshot calculates progress, percentage, remaining ml, and goal state accurately")
    func snapshotCalculations() {
        let now = Date.now
        let snapshot = HydroWidgetSnapshot(todayTotalMl: 1500, dailyGoalMl: 2000, updatedAt: now)

        #expect(snapshot.effectiveTotalMl(referenceDate: now) == 1500)
        #expect(abs(snapshot.progressFraction(referenceDate: now) - 0.75) < 0.001)
        #expect(snapshot.percentage(referenceDate: now) == 75)
        #expect(snapshot.remainingMl(referenceDate: now) == 500)
        #expect(!snapshot.isGoalReached(referenceDate: now))
    }

    @Test("Snapshot clamps progress at 1.0 when exceeding daily goal")
    func exceedingGoalClampsFraction() {
        let now = Date.now
        let snapshot = HydroWidgetSnapshot(todayTotalMl: 2500, dailyGoalMl: 2000, updatedAt: now)

        #expect(snapshot.progressFraction(referenceDate: now) == 1.0)
        #expect(snapshot.percentage(referenceDate: now) == 125)
        #expect(snapshot.remainingMl(referenceDate: now) == 0)
        #expect(snapshot.isGoalReached(referenceDate: now))
    }

    @Test("Snapshot automatically resets intake to zero when crossing midnight")
    func automaticMidnightReset() {
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 21, minute: 30))!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 0, minute: 1))!

        let snapshot = HydroWidgetSnapshot(todayTotalMl: 1800, dailyGoalMl: 2000, updatedAt: yesterday)

        #expect(snapshot.effectiveTotalMl(referenceDate: yesterday, calendar: calendar) == 1800)
        #expect(snapshot.effectiveTotalMl(referenceDate: today, calendar: calendar) == 0)
        #expect(snapshot.percentage(referenceDate: today, calendar: calendar) == 0)
        #expect(snapshot.remainingMl(referenceDate: today, calendar: calendar) == 2000)
        #expect(!snapshot.isGoalReached(referenceDate: today, calendar: calendar))
    }

    @Test("HydroWidgetStore saves and loads snapshots reliably")
    func storeRoundTrip() throws {
        let suiteName = "com.ferrandini.hydro.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let date = Date(timeIntervalSince1970: 1_796_480_000)
        HydroWidgetStore.saveSnapshot(todayTotalMl: 1250, dailyGoalMl: 2500, date: date, userDefaults: defaults)

        let loaded = HydroWidgetStore.loadSnapshot(userDefaults: defaults)
        #expect(loaded.todayTotalMl == 1250)
        #expect(loaded.dailyGoalMl == 2500)
        #expect(loaded.percentage(referenceDate: date) == 50)
    }

    @Test("Fixed AppIcon is populated in Asset Catalog and alternate sets are removed")
    func fixedAppIconAssetCheck() {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let assetsURL = repoRoot.appendingPathComponent("Hydro/Assets.xcassets")

        let primaryIconPNG = assetsURL.appendingPathComponent("AppIcon.appiconset/AppIcon.png")
        let alternateSet = assetsURL.appendingPathComponent("AppIcon-75.appiconset")

        #expect(FileManager.default.fileExists(atPath: primaryIconPNG.path))
        #expect(!FileManager.default.fileExists(atPath: alternateSet.path))
    }
}
