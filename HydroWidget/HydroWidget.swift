import SwiftUI
import SwiftData
import WidgetKit

/// Timeline entry carrying the hydration snapshot for a point in time.
struct HydroTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: HydroWidgetSnapshot
}

/// Provides live progress from the shared App Group SwiftData store and schedules clean midnight resets.
struct HydroTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> HydroTimelineEntry {
        HydroTimelineEntry(
            date: .now,
            snapshot: samplePreviewSnapshot(referenceDate: .now)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (HydroTimelineEntry) -> Void) {
        if context.isPreview {
            completion(HydroTimelineEntry(date: .now, snapshot: samplePreviewSnapshot(referenceDate: .now)))
            return
        }
        DispatchQueue.main.async {
            let snapshot = MainActor.assumeIsolated {
                Self.loadLiveSnapshot(referenceDate: .now)
            }
            completion(HydroTimelineEntry(date: .now, snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HydroTimelineEntry>) -> Void) {
        DispatchQueue.main.async {
            let now = Date.now
            let snapshot = MainActor.assumeIsolated {
                Self.loadLiveSnapshot(referenceDate: now)
            }
            let currentEntry = HydroTimelineEntry(date: now, snapshot: snapshot)

            // Schedule next refresh at start of tomorrow so the glass and logs reset to 0 cleanly at midnight.
            let calendar = Calendar.current
            let nextMidnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
            let midnightEntry = HydroTimelineEntry(date: nextMidnight, snapshot: snapshot)

            var entries: [HydroTimelineEntry] = [currentEntry]
            // Optional single pace checkpoint 1 hour ahead inside the day before midnight, staying well within WidgetKit budget.
            if let oneHourLater = calendar.date(byAdding: .hour, value: 1, to: now),
               oneHourLater < nextMidnight {
                let updatedSnapshot = MainActor.assumeIsolated {
                    Self.loadLiveSnapshot(referenceDate: oneHourLater)
                }
                entries.append(HydroTimelineEntry(date: oneHourLater, snapshot: updatedSnapshot))
            }
            entries.append(midnightEntry)

            completion(Timeline(entries: entries, policy: .atEnd))
        }
    }

    @MainActor
    private static func loadLiveSnapshot(referenceDate: Date) -> HydroWidgetSnapshot {
        let sharedDefaults = HydroWidgetStore.sharedDefaults()
        HydroWidgetStore.migrateSharedPreferencesIfNeeded(to: sharedDefaults)

        if let sharedURL = HydroModelContainerFactory.sharedStoreURL() {
            let (container, loadError, _) = HydroModelContainerFactory.makeSharedAppContainer(customStoreURL: sharedURL)
            if loadError == nil {
                let service = HydrationService(
                    modelContext: container.mainContext,
                    defaults: sharedDefaults,
                    widgetDefaults: sharedDefaults,
                    reloadWidgetsHandler: {}
                )
                let snapshot = service.buildWidgetSnapshot(
                    dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: sharedDefaults),
                    referenceDate: referenceDate
                )
                HydroWidgetStore.saveSnapshot(
                    todayTotalMl: snapshot.todayTotalMl,
                    dailyGoalMl: snapshot.dailyGoalMl,
                    date: snapshot.updatedAt,
                    lastLog: snapshot.lastLog,
                    recentLogs: snapshot.recentLogs,
                    paceStatus: snapshot.paceStatus,
                    expectedMl: snapshot.expectedMl,
                    deltaMl: snapshot.deltaMl,
                    userDefaults: sharedDefaults
                )
                return snapshot
            }
        }

        return HydroWidgetStore.loadSnapshot(userDefaults: sharedDefaults)
    }

    private func samplePreviewSnapshot(referenceDate: Date) -> HydroWidgetSnapshot {
        let sampleLogs = [
            WidgetLogSummary(
                id: UUID(),
                amountMl: 500,
                containerName: ContainerPreset.bottle.localizedName,
                containerIcon: "waterbottle.fill",
                timestamp: referenceDate.addingTimeInterval(-1800)
            ),
            WidgetLogSummary(
                id: UUID(),
                amountMl: 250,
                containerName: ContainerPreset.glass.localizedName,
                containerIcon: "drop.fill",
                timestamp: referenceDate.addingTimeInterval(-5400)
            ),
            WidgetLogSummary(
                id: UUID(),
                amountMl: 750,
                containerName: ContainerPreset.flask.localizedName,
                containerIcon: "flask.fill",
                timestamp: referenceDate.addingTimeInterval(-10800)
            )
        ]
        return HydroWidgetSnapshot(
            todayTotalMl: 1500,
            dailyGoalMl: 2000,
            updatedAt: referenceDate,
            lastLog: sampleLogs.first,
            recentLogs: sampleLogs,
            paceStatus: .onTrack,
            expectedMl: 1400,
            deltaMl: 100
        )
    }
}

/// Interactive Home Screen and Lock Screen widget displaying Hydro's filling glass, pace, logs, and quick-add buttons.
struct HydroProgressWidget: Widget {
    let kind: String = HydroWidgetStore.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HydroTimelineProvider()) { entry in
            HydroWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(Text(L10n.string("Daily Hydration")))
        .description(Text(L10n.string("Track your daily water intake with a filling glass.")))
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

@main
struct HydroWidgetBundle: WidgetBundle {
    var body: some Widget {
        HydroProgressWidget()
    }
}
