import SwiftUI
import SwiftData
import WidgetKit

/// Timeline entry for Apple Watch complications and the interactive Smart Stack widget.
struct HydroWatchTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: HydroWidgetSnapshot
}

/// Loads live hydration snapshots from the shared watchOS App Group store and schedules
/// automatic midnight resets at `00:00`.
struct HydroWatchTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> HydroWatchTimelineEntry {
        HydroWatchTimelineEntry(
            date: .now,
            snapshot: samplePreviewSnapshot(referenceDate: .now)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (HydroWatchTimelineEntry) -> Void) {
        if context.isPreview {
            completion(HydroWatchTimelineEntry(date: .now, snapshot: samplePreviewSnapshot(referenceDate: .now)))
            return
        }
        DispatchQueue.main.async {
            let snapshot = MainActor.assumeIsolated {
                Self.loadLiveSnapshot(referenceDate: .now)
            }
            completion(HydroWatchTimelineEntry(date: .now, snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HydroWatchTimelineEntry>) -> Void) {
        DispatchQueue.main.async {
            let now = Date.now
            let snapshot = MainActor.assumeIsolated {
                Self.loadLiveSnapshot(referenceDate: now)
            }
            let currentEntry = HydroWatchTimelineEntry(date: now, snapshot: snapshot)

            let calendar = Calendar.current
            let nextMidnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
            let midnightEntry = HydroWatchTimelineEntry(date: nextMidnight, snapshot: snapshot)

            var entries: [HydroWatchTimelineEntry] = [currentEntry]
            if let oneHourLater = calendar.date(byAdding: .hour, value: 1, to: now),
               oneHourLater < nextMidnight {
                let updatedSnapshot = MainActor.assumeIsolated {
                    Self.loadLiveSnapshot(referenceDate: oneHourLater)
                }
                entries.append(HydroWatchTimelineEntry(date: oneHourLater, snapshot: updatedSnapshot))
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
            let (container, loadError, _) = HydroModelContainerFactory.makeSharedAppContainer(
                customStoreURL: sharedURL,
                defaults: sharedDefaults
            )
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
        HydroWidgetSnapshot(
            todayTotalMl: 1250,
            dailyGoalMl: 2000,
            updatedAt: referenceDate,
            paceStatus: .onTrack,
            expectedMl: 1200,
            deltaMl: 50
        )
    }
}

/// watchOS WidgetKit configuration supporting Watch Face complications (`.accessoryCircular`,
/// `.accessoryCorner`, `.accessoryInline`) and the interactive Smart Stack (`.accessoryRectangular`).
struct HydroWatchProgressWidget: Widget {
    let kind: String = HydroWidgetStore.watchWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HydroWatchTimelineProvider()) { entry in
            HydroWatchWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(L10n.string("Watch Hydration")))
        .description(Text(L10n.string("View your hydration progress and log +250 ml from your Watch.")))
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

@main
struct HydroWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        HydroWatchProgressWidget()
    }
}
