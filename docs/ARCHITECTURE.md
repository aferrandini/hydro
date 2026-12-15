# Hydro — Architecture & Technical Specifications

## 1. Overview & System Philosophy

**Hydro** is a modern, privacy-focused **iOS 17+** and **watchOS 10+** water intake tracking application crafted with **SwiftUI**, **SwiftData**, **Swift Charts**, **WidgetKit**, and **WatchConnectivity**. 

### Core Design Principles
- **Offline-First & Private:** All hydration data is stored locally on-device using SwiftData without third-party tracking, network telemetry, or mandatory accounts.
- **Declarative & Reactive:** Fully leverages SwiftUI's declarative view hierarchy and SwiftData's native `@Query` macro to achieve automatic UI updates with zero boilerplate synchronization code.
- **Frictionless Interaction:** Logging water intake must take under two seconds. Prominent quick-add controls, fluid spring animations, and tactile haptic feedback incentivize consistent habit formation.
- **Native Platform Conventions:** Built specifically for iOS 17+ adopting the latest Apple Human Interface Guidelines (HIG), Dynamic Type, Dark Mode, and accessibility standards.

---

## 2. Architecture Pattern: Modular SwiftUI + SwiftData MV + HydrationService

Hydro utilizes a **SwiftUI + SwiftData Model-View (MV)** architecture backed by a centralized domain and persistence service (`HydrationService`) and pure calculation engine (`HydrationCalculator`) across five coordinated targets (`Hydro` iOS app, `HydroWatch` watchOS app, `HydroWidget` iOS WidgetKit extension, `HydroWatchWidget` watchOS WidgetKit extension, and `HydroTests`).

```
                 ┌────────────────────────────────────────────────┐
                 │             Shared Core & Services             │
                 │  - HydroSchemaV1/V2 & App Group Hydro.store    │
                 │  - WaterLog & CustomContainer (@Model)         │
                 │  - HydrationService & HydrationCalculator      │
                 │  - Hydro/Intelligence/ (Pace/Habit/Pred/Stats) │
                 │  - Hydro/Reminders/ (Engine & Manager)         │
                 │  - Hydro/Intents/ (AppIntents + WatchIntents)  │
                 │  - Hydro/HealthKit/ (HealthKitService)         │
                 │  - HydroTheme & Localization.swift (.xcstrings)│
                 │  - Hydro/Sync/ (WatchSyncPayload/Manager/Queue)│
                 └───────────┬──────────────────────────┬─────────┘
                             │                          │
        ┌────────────────────▼──────────┐   ┌───────────▼─────────────────┐
        │       Hydro (iOS 17+)         │   │   HydroWatch (watchOS 10+)  │
        │       HydroApp.swift          │◄─►│     HydroWatchApp.swift     │
        │  - ContentView / History      │WC │  - WatchMainView (Vertical) │
        │  - Settings / ContainersMgmt  │   │  - WatchContent / Custom    │
        │  - ReminderNotificationMgr    │   │  - WatchLogs / WatchSettings│
        └────────────┬──────────────────┘   └────────────┬────────────────┘
                     │ App Group (iOS)                   │ App Group (watchOS)
        ┌────────────▼──────────────────┐   ┌────────────▼────────────────┐
        │   HydroWidget (WidgetKit)     │   │ HydroWatchWidget (watchOS)  │
        │  - HydroProgressWidget        │   │ - HydroWatchProgressWidget  │
        │    (Small/Medium/Large/Lock)  │   │   (Circular/Corner/Inline/  │
        │  - Interactive AppIntents     │   │    Smart Stack +250 ml)     │
        └───────────────────────────────┘   └─────────────────────────────┘
```

### Why MV + Central `HydrationService`?
In iOS 17 with SwiftData:
1. **SwiftData `@Query` Drives Reactive Reads:** Views observe SwiftData automatically with `@Query` (using scoped predicates like today's start-of-day on `ContentView` and `WatchLogsView`).
2. **Single Write & Business-Rule Funnel (`HydrationService`):** All mutations (`addLog`, `updateLog`, `deleteLog`, `undoLastLog`, container CRUD) pass through `@MainActor HydrationService`, guaranteeing validation, `HydroWidgetStore` timeline refresh, `WatchSyncManager` broadcast, and guarded Undo token tracking without duplicating logic across views.
3. **Pure Shared Domain (`HydrationCalculator`):** Daily totals, percentages, remaining ml, 7-day rolling summaries, and grouping live in `HydrationCalculator`, reused identically across iOS, watchOS, WidgetKit, and unit tests.

---

## 3. Data Model & Storage

### 3.1 Versioned Schema & WaterLog Entity (`HydroSchema.swift`, `WaterLog.swift`)
Persistence is versioned via `HydroSchemaV1` → `HydroSchemaV2` and `HydroMigrationPlan` (lightweight non-destructive migration) and constructed safely via `HydroModelContainerFactory`:

- `WaterLog` (`HydroSchemaV2`) fields (all non-optional attributes carry property-level defaults, zero `@Attribute(.unique)`, CloudKit-compatible):
  - `id: UUID = UUID()`, `timestamp: Date = Date()`, `amountMl: Double = 0.0`, `containerType: String = "Glass"` (all preserved from V1)
  - `source: String = "ios_app"` (`IntakeSource` rawValue)
  - `updatedAt: Date?` (timestamp of last edit for sync conflict resolution)
  - `containerID: UUID?`, `containerIconOverride: String?`, `containerColorHex: String?`

### 3.2 CustomContainer Entity (`CustomContainer.swift`)
User-customizable container presets persisted in SwiftData (all non-optional attributes carry property-level defaults, zero `@Attribute(.unique)`, CloudKit-compatible):
- Fields: `id: UUID = UUID()`, `name: String = ""`, `amountMl: Double = 250.0`, `icon: String = "drop.fill"`, `colorHex: String = "#007AE6"`, `sortOrder: Int = 0`, `isActive: Bool = true`, `presetKey: String?`.
- On first launch, `HydrationService.seedDefaultContainersIfNeeded()` idempotently seeds `Glass` (250 ml), `Bottle` (500 ml), `Flask` (750 ml), and `Mug` (350 ml) — guarded on watchOS when `hydro.watchsync.containersUpdatedAt.v1` is already present so authoritative iPhone catalogs are not overwritten.
- **Authoritative iPhone → Apple Watch Catalog Sync (`WatchSyncPayload.swift`, `WatchSyncManager.swift`):** Any `HydrationService` container mutation on iOS (`createContainer`, `updateContainer`, `deleteContainer`, `setContainerActive`, `reorderContainers`) triggers `WatchSyncManager.syncContainers(...)` with monotonic `containersUpdatedAt` timestamps (`WatchCustomContainerDTO` + `PendingSyncOperation.containerCatalog` coalescing offline). On watchOS (`appliesRemoteContainerCatalog == true`), `WatchSyncMerger.mergeContainers(...)` skips stale timestamps (`<= lastAppliedCatalogUpdatedAt`), matches incoming entries by `UUID` first and case-insensitive `presetKey` second (preventing duplicate seeded defaults), updates/inserts active and inactive presets, and removes Watch presets absent from the iPhone snapshot without touching historical `WaterLog` entries.

### 3.3 User Preferences Persistence (`UserDefaults` & App Group)
On both iOS (`Hydro`, `HydroWidget`) and watchOS (`HydroWatch`, `HydroWatchWidget`), 29 shared user preference keys (`HydroWidgetStore.sharedPreferenceKeys` — covering `dailyGoalMl`, `preferredVolumeUnit`, `dailyGoalUpdatedAt`, schedule bounds, reminder configuration/rules/pause state, `smartInsightsEnabled`, WatchSync tombstones, `containersUpdatedAt`, `preferredVolumeUnitUpdatedAt` & `pendingOps`, HealthKit enabled/ledger/sync state, adaptive goal workout/weather/auto-apply/daily-boost keys, and `hydro.icloud.syncEnabled.v1`) live in the App Group suite (`group.com.ferrandini.hydro.app`) via `HydroWidgetStore.sharedDefaults()` (alongside `hydro.adaptiveGoal.weatherCache.v1` with a 60-minute TTL). `HydroWidgetStore.preferredVolumeUnit(defaults:)` / `setPreferredVolumeUnit(_:defaults:)` keep `.standard` and App Group defaults synchronized (triggering `WatchSyncManager` sync via `PendingSyncOperation.preferredVolumeUnit` and `HydroWidgetStore.reloadWidgets(force: true)`). `HydroWidgetStore.baseDailyGoalMl(...)` reads the unadjusted user base target, while `HydroWidgetStore.effectiveDailyGoalMl(referenceDate:)` adds any active same-day adaptive boost (`<= 1,000 ml`, globally capped at `5,000 ml`) so `ContentView`, `HydroWidget`, Siri `AppIntents`, and `ReminderNotificationManager` stay synchronized and revert automatically to `baseDailyGoalMl` at midnight `00:00`. `HydroWidgetStore.migrateSharedPreferencesIfNeeded()` runs on launch to copy any missing keys per-key from `UserDefaults.standard` without gating on `migrationFlagKey` (`hydro.sharedPreferences.migrated.v1`) and without overwriting existing App Group edits, and SwiftUI binds to the suite via `.defaultAppStorage(...)`. Sharing `UserDefaults` on watchOS also lets `HydroWatchWidget` (`WatchWidgetExecutor` / `WatchSyncPendingStore`) enqueue `PendingSyncOperation.upsert` items directly into `hydro.watchsync.pendingOps.v1` for `WatchSyncManager` in `HydroWatch` to flush to the paired iPhone without duplicates.

### 3.4 Container Lifecycle, Shared App Group Store & Legacy Incorporation
`HydroModelContainerFactory.makeSharedAppContainer(defaults: HydroWidgetStore.sharedDefaults(), cloudKitSyncEnabled: ...)` resolves `HydroModelContainerFactory.sharedStoreURL()` (`<AppGroup>/Library/Application Support/Hydro.store`) on both iOS and watchOS (`#if os(iOS) || os(watchOS)`), returns `(container, loadError, didFallbackFromCloudKit)`, and handles CloudKit activation/fallback plus all legacy upgrade scenarios non-destructively before falling back to an in-memory container if disk setup fails:
- **Opt-In CloudKit & Safe Local Fallback:** When `cloudKitSyncEnabled == true` (opt-in `hydro.icloud.syncEnabled.v1`, default `false`) and `canAttemptCloudKitInCurrentProcess` allows it (main iOS app only — WidgetKit extensions, `watchOS`, SwiftPM, and `XCTest` always use `.none`), `makeContainer` configures `cloudKitDatabase: .private("iCloud.com.ferrandini.hydro.app")`. If opening the CloudKit container throws, `makeAppContainer` automatically falls back to `cloudKitDatabase: .none` on the exact same `Hydro.store` disk URL and signals `didFallbackFromCloudKit = true` without data loss.
- **Scenario A — First-time App Group copy:** `migrateLegacyStoreIfNeeded(from:to:)` copies the highest-priority legacy store (`default.store` + `-wal` / `-shm` sidecars) into `Hydro.store` when the shared store does not yet exist (including Watch Sandbox `default.store` -> Watch App Group `Hydro.store` on watchOS).
- **Scenario B — Non-destructive incorporation into an existing V2 store:** `incorporateAllLegacyStoresIfNeeded(into:)` scans `legacyCandidateStoreURLs()` across **both** `<AppGroup>/Library/Application Support/` (`default.store` + other non-`Hydro.store`, non-`.v1backup` `*.store` files, prioritized first for App-Group-era `ModelConfiguration(groupContainer: .automatic)` installs) and `<Sandbox>/Library/Application Support/` (`default.store`, `<BundleID>/default.store`, and other non-`Hydro.store`, non-`.v1backup` `*.store` files). Stores already processed under `hydro.legacyStore.incorporated.v2.<base64Path>` are skipped; remaining stores are copied to a temporary directory (`makeContainer` first, and if that throws or yields `0` logs, a fresh disposable temp copy opened via `SQLITE_OPEN_READWRITE` + `PRAGMA wal_checkpoint(TRUNCATE);` in `readLegacyRowsViaSQLite` so uncommitted `-wal` frames on `ZWATERLOG` and `ZCUSTOMCONTAINER` are always replayed without mutating the source store), deduplicated by `UUID` and `presetKey`, and normalized with `IntakeSource.iosApp.rawValue` when `source` is empty.
- **Scenario C — Unversioned / incompatible legacy store recovery:** `makeAppContainer(url:)` catches container-open errors on unversioned v1.x stores, extracts rows via `readLegacyStoreDataSafely`, moves the original store (+ sidecars) to a `.v1backup` copy, opens a fresh `HydroSchemaV2` store at `url`, and merges recovered records back in.
- **Launch snapshot refresh:** `HydroApp.init()` and `HydroWatchApp.init()` wire `WatchSyncManager`, call `service.seedDefaultContainersIfNeeded()`, and refresh widgets immediately via `service.refreshWidgetSnapshot(dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(), forceReload: true)` (reloading `HydroProgressWidget` on iOS and `HydroWatchProgressWidget` on watchOS) so widgets and Watch complications reflect incorporated legacy logs at startup. `HydroApp` and `HydroWatchApp` inject both `ModelContainer` and `@StateObject HydrationService` into `MainTabView` and `WatchMainView`.

---

## 4. Screen Flow & Navigation

Hydro uses a tabbed navigation interface (`TabView`) providing instant access to the three core areas:

```
                          MainTabView (TabView)
                                    │
         ┌──────────────────────────┼──────────────────────────┐
         ▼                          ▼                          ▼
   [Dashboard]                  [History]                  [Settings]
  (ContentView)               (HistoryView)              (SettingsView)
         │                          │                          │
         ├─ Daily Progress Ring     ├─ 7-Day Chart             ├─ Daily Goal
         ├─ Quick-Add Buttons       ├─ Daily Goal Marker       ├─ Unit Info
         ├─ Custom Intake Sheet     └─ Grouped History List    └─ Clear Data
         ├─ Celebration Banner
         └─ Today's Logs (Swipe Del)
```

### 4.1 Today / Dashboard (`ContentView.swift`)
- **Header:** Displays current date and localized hydration status headline.
- **Progress Ring (`ProgressRingView`):** Dynamic Type-aware (`@ScaledMetric`, `dynamicTypeSize.isAccessibilitySize`) protagonist ring showing intake, goal, percentage, and remaining ml.
- **Celebration Badge:** Animated banner displayed when `isGoalMet` is true.
- **Hydration Insight Card (`HydrationInsightCard.swift`):** Optionally toggled via `@AppStorage("smartInsightsEnabled")`, presenting pace badge (icon + color + text), expected intake + delta, elapsed time since last intake, conditional `GoalPrediction` ETA, and calm guidance.
- **Dynamic Quick-Add Buttons & Undo Banner:** Renders active `CustomContainer` items (`>= 44×44 pt` targets) with an inline `Containers` link to `ContainersManagementView`, `+` for `CustomIntakeSheet`, and a non-intrusive Undo pill backed by `HydrationService.undoLastLog()`.
- **Today's Logs List:** Filtered today's entries with tap-to-edit (`CustomIntakeSheet(editingLog:)`) and confirmation-guarded deletion.

### 4.2 History & Trends (`HistoryView.swift`)
- **Time Horizon Selector (`HistoryTimeRange`):** Segmented picker switching between **7D**, **30D**, and **12M**.
- **Evolution Chart:** Rendered using **Swift Charts** (`BarMark` + `RuleMark` daily goal line) tailored to 7-day daily bars, 30-day daily bars, or 12-month monthly average bars (`MonthStatistics`).
- **Statistics Summary Grid:** Active-day average, compliance percentage, current & best streaks, and period comparison (`weeklyComparison` / `monthlyComparison` / `yearlyComparison`).
- **Interactive Monthly Calendar (`HistoryCalendarCard.swift`):** Month-by-month grid (`StatisticsEngine.calendarMonthGrid`) with icon+color markers (`.goalMet`, `.belowGoal`, `.noData`) and tap-to-inspect day detail pill.
- **24-Hour Distribution (`HourlyDistributionCard.swift`):** Hourly bar chart highlighting learned `peakHours`.
- **Historical Log List:** Grouped disclosure cards (`HydrationCalculator.groupedLogsByDay`) supporting tap-to-edit and confirmed deletion via `HydrationService`.

### 4.3 Settings (`SettingsView.swift`, `ContainersManagementView.swift`, `ReminderSettingsView.swift`)
Organized into **8 Apple HIG sections**:
1. **Daily Goal:** `Slider`, `Stepper`, and quick preset chips (`>= 44 pt` height).
2. **Schedules:** `Day Starts` and `Day Ends` pickers shared by `HydrationPaceEngine` and `ReminderEngine`.
3. **Reminders:** Quick toggle, mode summary, link to `ReminderSettingsView`, and permission-denied iOS Settings link.
4. **Containers:** Active count, link to `ContainersManagementView`, and standard measurements disclosure.
5. **Intelligence:** `smartInsightsEnabled` toggle plus live on-device `HabitLearningEngine` confidence & peak hours (honest "Collecting data" state when insufficient).
6. **Integrations:** Live `HydroWidget` snapshot, live `WatchSyncManager` Apple Watch status (with `pendingOperationsCount` badge), live `Siri & Shortcuts` availability (`HydroShortcutsProvider`), and `NavigationLink` to `HealthKitSettingsView` with live Apple Health opt-in/permission status.
7. **Privacy:** 100% on-device SwiftData storage, zero external servers/analytics, and live notification permission status.
8. **Data Management:** Stored entry count, confirmed "Clear All Data" purge, and dynamic `Bundle.main` version/build display.

---

## 4A. Apple Watch App (`HydroWatch`) & Two-Way Sync (`WatchConnectivity`)

### 4A.1 watchOS Navigation (`HydroWatchApp.swift` & `WatchMainView`)
`HydroWatch` targets **watchOS 10.0+** and uses a vertical-paged `TabView` (`.tabViewStyle(.verticalPage)`), wired to `HydrationService`:
1. **`WatchContentView`**: Compact `118×118` circular progress ring, goal-reached badge or remaining ml badge (`"X ml left"`), guaranteed one-tap `+250 ml` and `+500 ml` quick-adds alongside active `CustomContainer` items, custom intake trigger, and a subtle Undo button when `canUndoLastLog` is true.
2. **`WatchLogsView`**: Scoped `@Query` of today's `WaterLog` entries with tap-to-edit (`WatchCustomIntakeView`) and confirmed deletion via `HydrationService`.
3. **`WatchSettingsView`**: Digital Crown goal adjustment (`500 ml – 5,000 ml`), quick goal presets (`1500`, `2000`, `2500`, `3000` ml), live iPhone companion status (`Connected` / `Standby`, `Companion App`, `Last Sync`, `Pending Queue`), and manual `Sync Now` (flushes queued offline operations + pushes full state).
4. **`WatchCustomIntakeView`** (modal sheet): Supports both adding and editing logs using Digital Crown rotation (`.digitalCrownRotation(..., by: 25.0)` up to `3000.0 ml`), `+/- 50 ml` step controls, container selector, and read-only source metadata in edit mode.

### 4A.2 Bidirectional Sync Engine & Offline Queue (`Hydro/Sync/`)
Because each device maintains its own local SwiftData SQLite store, synchronization uses a deterministic event + queue + snapshot protocol over `WatchConnectivity` (`WCSession`):

- **`WatchSyncPayload.swift`**:
  - `WatchWaterLogDTO`: Codable representation of `WaterLog` including `source`, `updatedAt`, `containerID`, `containerIconOverride`, and `containerColorHex`.
  - `PendingSyncOperation`: Codable offline queue items (`.upsert(WatchWaterLogDTO)`, `.delete(id:deletedAt:)`, `.goalUpdate(goalMl:updatedAt:)`) persisted under `hydro.watchsync.pendingOps.v1` and coalesced per `UUID` via `WatchSyncMerger.coalescingPendingOperations(...)`.
  - `WatchSyncPayload`: ISO-8601 JSON-encoded envelope containing `logs`, `deletedLogIDs`, `deletedLogTimestamps`, `dailyGoalMl`, `dailyGoalUpdatedAt`, and `sentAt`.
  - `WatchSyncMerger`: Pure, platform-independent merge engine testable via `swift test` on macOS:
    1. **Deletion Tombstones**: Applies incoming `deletedLogIDs`/`deletedLogTimestamps` against local records and preserves `[UUID: Date]` tombstones (`tombstoneDate >= incomingUpdatedAt` blocks stale upserts).
    2. **UUID Deduplication & Remote Edit Merging**: Inserts new `WaterLog` records and resolves simultaneous Watch/iPhone edits deterministically when `incomingUpdatedAt > existingUpdatedAt` (emitting `didApplyRemoteChangesNotification` so active Undo tokens on modified logs are invalidated).
    3. **Latest-Write-Wins Goal Resolution**: Accepts incoming `dailyGoalMl` when `dailyGoalUpdatedAt` is newer than the local `goalUpdatedAt` timestamp (or when local `currentGoalUpdatedAt == nil` and the incoming goal actually differs).
- **`WatchSyncManager.swift`**:
  - `@MainActor` `WCSessionDelegate` singleton shared by `Hydro` and `HydroWatch`, persisting timestamped tombstones (`[UUID: Date]` under `hydro.watchsync.deletedTimestamps.v2`) and pending offline operations (`pendingOperationsCount`).
  - Dispatches updates via `sendMessage` when `session.isReachable`, falls back to `transferUserInfo` + `updateApplicationContext`, and automatically flushes `PendingSyncOperation` queues upon `activationDidCompleteWith`, `sessionReachabilityDidChange`, or `syncFullState()`.
  - On iOS (`#if os(iOS)`), incoming Watch changes automatically update `HydroWidgetStore.saveSnapshot(...)` and call `HydroWidgetStore.reloadWidgets()`.

---

## 4B. Local Intelligence Engine (`Hydro/Intelligence/`)

All intelligence calculations run **100% on-device and deterministically** (no network calls, external APIs, or generative models) over pure value-type `HydrationLogSample` snapshots (`id`, `timestamp`, `amountMl`, `containerType`, `source`).

### 4B.1 `HydrationPaceEngine`
- **Window Resolution:** Supports daytime schedules (`startHour < endHour`, e.g. `08:00...22:00`), full-day (`startHour == endHour`, 24h), and overnight wrap-around shifts (`startHour > endHour`, e.g. `22:00...06:00`), strictly honoring `calendar.timeZone`. For overnight shifts while active, sums logs within `[window.start, window.end]` so prior pre-shift daytime logs do not skew the shift total.
- **Expected Intake Formula:**
  $$\text{elapsedFraction} = \text{clamp}_{[0,1]}\!\left(\frac{\text{now} - \text{window.start}}{\text{window.end} - \text{window.start}}\right), \qquad \text{expectedMl} = \text{dailyGoalMl} \times \text{elapsedFraction}$$
  (Before `window.start`: `expectedMl = 0`; at/after `window.end`: `expectedMl = dailyGoalMl`.)
- **Classification Thresholds (`PaceThresholds.default`):**
  - Baseline denominator: $\text{baseline} = \max(\text{expectedMl}, 150.0\text{ ml})$ (`minimumComparisonBaselineMl = 150.0` prevents noisy percentage swings near `startHour`).
  - Relative delta: $r = (\text{actualMl} - \text{expectedMl}) / \text{baseline}$.
  - If goal is already met (`actualMl >= dailyGoalMl`): `.ahead` when `expectedMl < dailyGoalMl` or `actualMl >= dailyGoalMl * 1.10`, else `.onTrack`.
  - Otherwise: `r >= +0.10` → `.ahead`, `r >= -0.10` → `.onTrack`, `r >= -0.25` → `.slightlyBehind`, `r < -0.25` → `.behind`.

### 4B.2 `HabitLearningEngine`
- **Sufficiency Guards (`HabitAnalysisConfig.default`):** `minActiveDays = 5`, `minTotalLogs = 10`, `lookbackDays = 60`, `emaAlpha = 0.30`. If either `activeDaysCount < 5` or `totalLogsCount < 10`, returns `HabitProfile.insufficient(...)` (`hasSufficientData = false`, `confidence = .insufficient`, `confidenceScore = 0.0`, and `nil` learned metrics).
- **Extracted Metrics:**
  - `typicalFirstIntakeMinutesFromMidnight`: Median minute-of-day of the first intake across active days.
  - `slotDistribution`: Fraction of total volume across `DaySlot` buckets (`morning` 05–11, `midday` 12–15, `afternoon` 16–19, `eveningNight` 20–04).
  - `hourlyAverageMl` & `peakHours`: Mean ml per active day for each hour `0...23` and top 3 non-zero hours.
  - `averageIntervalMinutes` & `medianIntervalMinutes`: Mean and median same-day gaps (`>= 1 min`) between consecutive intakes.
  - `weekdayAverageMl`, `weekendAverageMl`, `weekendDeltaPercent`, and `emaDailyIntakeMl` (Exponential Moving Average with $\alpha = 0.30$).
- **Confidence Scoring:**
  $$\text{confidenceScore} = 0.6 \times \min\!\left(1, \frac{\text{activeDaysCount}}{21}\right) + 0.4 \times \min\!\left(1, \frac{\text{totalLogsCount}}{60}\right)$$
  Mapped to `.high` (`>= 0.75`), `.medium` (`>= 0.45`), `.low` (`< 0.45`).

### 4B.3 `GoalPredictionEngine`
- **Calm Forecast & Strict Non-Guessing Policy:**
  - If `isGoalReached || remainingMl <= 0` → `.goalAlreadyReached` (`predictedCompletionDate = nil`).
  - If `now >= activeWindowEnd` → `.outsideActiveWindow` (or `.insufficientData` if no today logs and no habit profile).
  - Requires `>= 2` today logs (or `>= 1` log with `>= 30 min` elapsed when a reliable `HabitProfile` exists) to compute `observedHourlyRate` (`effectiveHours = max(0.5, elapsedMinutes / 60)`).
  - When both observed and learned rates exist, blends them (`0.65 * observed + 0.35 * learned` when `todayLogs.count >= 3`, else `0.45 * observed + 0.55 * learned`).
  - Rejects rates below `10.0 ml/h` (`minMeaningfulRateMlPerHour`) as `.insufficientData`, and suppresses ETAs falling past `activeWindowEnd` as `.outsideActiveWindow`. Never encourages rapid consumption.

## 4B.4 `StatisticsEngine`
- **No-Data vs. Below-Goal Distinction:** Classifies each calendar day as `.noData` (0 logged entries), `.belowGoal` (`logCount > 0` and `< dailyGoalMl`), or `.goalMet` (`>= dailyGoalMl`).
- **Metrics:** Active-day average and compliance percentage (`daysGoalMetCount / daysWithDataCount * 100`), `currentStreakDays` (anchored on today or yesterday if today is still in progress), `bestStreakDays`, 7-day / 30-day / 12-month `PeriodComparison` deltas, `last12Months` (`MonthStatistics`), `calendarMonthGrid` (`CalendarDayCell` 7-column padding & status mapping), and 24h distribution (`hourlyDistribution`).

### 4B.5 Opt-In Adaptive Daily Goal (`AdaptiveGoalEngine`, `WeatherContextService`, `AdaptiveGoalCoordinator`)
- **Pure Engine (`AdaptiveGoalEngine.swift`):** Evaluates `WorkoutActivitySample`s and `DailyWeatherSnapshot?` against `AdaptiveGoalConfig` (`workoutAdjustmentEnabled: false`, `weatherAdjustmentEnabled: false`, `autoApplyDailyAdjustment: false`, `maxCombinedAdjustmentMl: 1000.0`, `stepMl: 50.0`) and `AdaptiveDailyGoalState?`:
  - **Workouts:** Baseline `400 ml/h` (`baselineWorkoutRateMlPerHour`) over today's logged workouts, scaling smoothly up to `1.25x` (`500 ml/h`) when average `activeEnergyKcal / durationMinutes > 7 kcal/min`, rounded to `50 ml`.
  - **Weather (`effectiveTemperatureCelsius = max(temperatureCelsius, highTemperatureCelsius ?? temperatureCelsius)`):** `< 25 °C -> 0`, `25..<30 °C -> +200 ml`, `30..<35 °C -> +400 ml`, `>= 35 °C -> +600 ml`, plus `+100 ml` when `effectiveTemp >= 26 °C && humidityPercent >= 70%`, rounded to `50 ml`.
  - **Caps & Day Rollover:** Combined supplement is capped at `1,000 ml/day` (`maxCombinedAdjustmentMl`) and `baseGoalMl + supplement <= 5,000 ml` (`HydrationCalculator.maxDailyGoalMl`). `AdaptiveDailyGoalState` (`appliedAdjustmentMl`, `appliedDate`, `dismissedDate`) expires whenever `!calendar.isDate(stateDate, inSameDayAs: now)`, resetting cleanly to `baseGoalMl` at `00:00`.
- **Zero-Prompt Context Clients & Coordinator:**
  - `HealthKitClientProtocol` adds `workoutAuthorizationStatus()`, `requestWorkoutAuthorization()`, and `fetchWorkouts(from:to:)` (`HKWorkoutType.workoutType()` + `totalEnergyBurned` in `SystemHealthKitClient`); `WeatherClientProtocol` (`WeatherContextService.swift`) wraps `WeatherKit` + `CoreLocation` (`kCLLocationAccuracyKilometer`, `com.apple.developer.weatherkit` entitlement, bilingual `NSLocationWhenInUseUsageDescription`) behind `SystemWeatherClient` and `NoopWeatherClient`.
  - `@MainActor AdaptiveGoalCoordinator` (`HydroApp.swift` environment object) checks permissions passively and refreshes enabled signals only after user opt-in in `AdaptiveGoalSettingsView`, caching today's weather for 60 minutes (`hydro.adaptiveGoal.weatherCache.v1`), surfacing Apply/Dismiss/Active controls inside `HydrationInsightCard`, and updating `HydroWidgetStore.effectiveDailyGoalMl(...)` without mutating `baseDailyGoalMl`.

---

## 4C. Smart Adaptive Reminders (`Hydro/Reminders/`)

### 4C.1 Configuration & Dispatch Tracking (`ReminderConfiguration.swift`)
- `ReminderMode`: `.smart` (adaptive pace & habit-aware) vs. `.manual` (on-the-hour within configured window/days).
- `ReminderConfiguration`: `isEnabled`, `mode`, `startHour`/`endHour` (`0...23`), `activeWeekdays` (`1...7`), `minimumIntervalMinutes` (`30...180`, default `60`), `maxDailyNotifications` (`1...12`, default `6`), `snoozeDurationMinutes` (`15...120`, default `30`), `snoozedUntil`, `pausedUntil`.
- `ReminderPreferencesStore`: Persists settings in `UserDefaults` (preserving compatibility with `remindersEnabled`, `reminderStartHour`, `reminderEndHour`) and stores up to 100 dispatch timestamps over a 7-day rolling window (`hydro.reminders.dispatchHistory.v1`).

### 4C.2 Deterministic Planner (`ReminderEngine.swift`)
`ReminderEngine.evaluate(...)` produces a side-effect-free `ReminderPlan` (`shouldCancelAllPending`, `identifiersToCancel`, `scheduledReminders`, `skipReason`, `paceEvaluation`):
1. **Hard Guards:** Cancels all managed identifiers (`hydro.smart.reminder.*` and legacy `hydro.hydration.reminder.*`) when disabled, when `ReminderAuthorizationState` is `.denied` or `.notDetermined`, when `dailyGoalReached` is true, when `pausedUntil > now`, when daily dispatch quota is exhausted, or when today's window start falls on an inactive weekday.
2. **Smart Mode (`.smart`):** Suppresses alerts when `pace.status == .ahead`. Computes `earliest` fire time respecting `snoozedUntil`, `lastIntakeDate + minimumIntervalMinutes`, `lastDispatchDate + minimumIntervalMinutes`, and—when `todayLogs.isEmpty` and `habitProfile.confidence >= .medium`—the user's learned `typicalFirstIntakeMinutesFromMidnight`. Spaces follow-up slots by `max(minInterval, 3600s)` when behind/slightly behind or `max(minInterval, 5400s)` when on track, using calm localized templates (`ReminderMessageKind`).
3. **Manual Mode (`.manual`):** Generates on-the-hour candidates within `[activeWindowStart, activeWindowEnd]` honoring `minimumIntervalMinutes`, `snoozedUntil`, and `maxDailyNotifications`.

### 4C.3 Notification Coordinator & Background Refresh (`ReminderNotificationManager.swift`)
- Uses injectable `NotificationCenterClient` (`SystemNotificationCenterClient` in production, `MockNotificationCenterClient` in unit tests).
- Registers `UNNotificationCategory` (`HYDRO_HYDRATION_REMINDER`) with three actions:
  - `HYDRO_ACTION_LOG_250` (`+250 ml` via `HydrationService.addLog(..., source: .notificationAction)`)
  - `HYDRO_ACTION_SNOOZE` (sets `snoozedUntil`)
  - `HYDRO_ACTION_PAUSE_TODAY` (pauses until tomorrow's `startHour`)
- Re-evaluates automatically on `HydrationService.didMutateLogsNotification`, `WatchSyncManager.didApplyRemoteChangesNotification`, foreground activation, settings changes, and iOS `BGAppRefreshTask` (`com.ferrandini.hydro.app.reminder-refresh` + `UIBackgroundModes: ["fetch"]` in `Hydro/Info.plist`). Legacy `Hydro/ReminderScheduler.swift` remains intact for backward compatibility.

---

## 4D. Interactive Widgets & Siri (`HydroWidget/` & `Hydro/Intents/`)

### 4D.1 Interactive WidgetKit Surfaces (`HydroWidget.swift` & `HydroWidgetView.swift`)
- `HydroTimelineProvider` queries the shared App Group SwiftData container via `HydrationService.buildWidgetSnapshot(...)` (falling back to `HydroWidgetStore.loadSnapshot()`), scheduling a 1-hour pace checkpoint and a midnight reset entry with `.atEnd` policy. Passive reloads are throttled via `HydroWidgetStore.reloadWidgets(force: false)` to preserve WidgetKit budget.
- `HydroProgressWidget` supports 6 families while keeping `WaterGlassView` as its signature visual:
  - **`.systemSmall`**: `WaterGlassView`, percentage, consumed `ml`, and daily goal `ml`.
  - **`.systemMedium`**: `WaterGlassView`, progress bar, consumed/remaining `ml`, and `lastLog`.
  - **`.systemLarge`**: `WaterGlassView`, progress, `PaceStatus` + expected/delta, up to 3 `recentLogs`, and interactive quick-add buttons (`Button(intent: LogWaterAmountIntent(amountMl: 250 / 500 / 750))`).
  - **Lock Screen (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`) & StandBy / Night Mode:** Compact gauge, progress bar/goal summary, and inline text; `HydroWidgetEntryView` and `WaterGlassView` adapt to `@Environment(\.widgetRenderingMode)` (`.fullColor`, `.accented`, `.vibrant`) and `@Environment(\.showsWidgetContainerBackground)` with `.widgetAccentable()`, reinforced strokes, `.monospacedDigit()` readouts, and `HydrationVolumeFormatter` formatting so StandBy & red Night Mode render sharply without clipped numerals.
- `HydroWidget` defines the `HYDRO_WIDGET_EXTENSION` Swift compilation condition so shared `HydrationService` and `HydroIntentExecutor` exclude `WatchSyncManager` in the extension target.

### 4D.2 App Intents & Bilingual Siri Shortcuts (`Hydro/Intents/`)
- `HydroIntentExecutor` routes all widget button taps and Siri commands through `HydrationService` on the shared App Group `ModelContainer` and `UserDefaults`:
  - `LogWaterAmountIntent` (interactive widget button intent, `IntakeSource.widget`)
  - `Log250MlIntent`, `Log500MlIntent`, `Log750MlIntent`, `LogCustomWaterIntent` (with `ContainerPresetAppEnum`, optional `VolumeInputUnitAppEnum` `ml` / `fl oz` parameter defaulting to the user's active preference, and `IntakeSource.siri`)
  - `GetHydrationProgressIntent`, `GetRemainingWaterIntent` (returning localized `IntentDialog` responses formatted in the active volume unit)
- `HydroShortcutsProvider` (`AppShortcutsProvider`) exposes 5 shortcuts localized via `Hydro/en.lproj/AppShortcuts.strings` and `Hydro/es.lproj/AppShortcuts.strings` (e.g., *"Añadir un vaso de agua en Hydro"*, *"Consultar consumo diario en Hydro"*).

---

## 4E. Opt-In Apple HealthKit Integration (`Hydro/HealthKit/`)

- **`HealthKitService.swift`:** Coordinates two-way `HKQuantityType(.dietaryWater)` synchronization behind a testable `HealthKitClientProtocol` (`SystemHealthKitClient` on iOS, `NoopHealthKitClient` fallback).
  - **Strict Opt-In Privacy:** `isHealthKitEnabled` defaults to `false`; permissions (`NSHealthShareUsageDescription` and `NSHealthUpdateUsageDescription`, localized in `en.lproj/InfoPlist.strings` and `es.lproj/InfoPlist.strings`, plus `com.apple.developer.healthkit` entitlement) are requested only when the user enables sync or taps Authorize in `HealthKitSettingsView`. Denied/unavailable states degrade gracefully without affecting local SwiftData tracking.
  - **Loop & Duplicate Prevention (`HealthKitSyncLedger`):**
    1. **Outbound Export:** Tags saved HealthKit samples with `HKMetadataKeySyncIdentifier = "hydro.waterlog.<uuid>"`, `HKMetadataKeySyncVersion`, and `HydroOrigin = "Hydro"`, tracks exported versions in `HealthKitSyncLedger`, deletes HealthKit samples when removed from Hydro, and **never** re-exports logs whose `source == IntakeSource.healthKitExternal.rawValue`.
    2. **Inbound Import:** Filters out Hydro-origin samples via `isHydroSample(...)` (matching `syncIdentifierPrefix`, `HydroOrigin`, or app `bundleIdentifier`) and tracks `importedExternalSampleIDs` so external samples (`source: .healthKitExternal`) are imported once and never duplicated or resurrected. Concurrent sync passes coalesce via `activeSyncTask` and `isPerformingImportPass`.

---

## 4F. Opt-In iCloud Sync (`CloudKit`) & CSV/JSON Backup/Restore (`Hydro/Sync/`, `Hydro/Services/`, `Hydro/Views/DataBackupView.swift`)

- **`CloudKitSyncService.swift`:** Coordinates opt-in private iCloud sync (`iCloud.com.ferrandini.hydro.app` entitlement + `"remote-notification"` in `Hydro/Info.plist`, off by default via `hydro.icloud.syncEnabled.v1`). Exposes `CloudKitAccountState` behind `CloudKitClientProtocol` (`SystemCloudKitClient` / `NoopCloudKitClient`), tracks `requiresRestartToApply` (`isEnabled != activeAtLaunchEnabled`) and `didFallbackToLocalStore`, and passively listens to `NSPersistentStoreRemoteChangeNotification` when enabled to refresh WidgetKit timelines (`forceReload: false`) without triggering HealthKit export loops or reminder storms.
- **`DataExportService.swift`:** Pure Foundation service providing:
  - `ExportTimeRange` (`.allTime`, `.last30Days`, `.last12Months`).
  - `generateCSV(...)`: UTF-8 RFC 4180 export (`id,timestamp_iso8601,amount_ml,container_type,source,updated_at,container_id`) with quoting/escaping and CSV formula-injection neutralization (prefixing leading `=`, `+`, `-`, `@`, `\t`, `\r` with `'`).
  - `generateJSON(...)` (`HydroBackupDocument`, `schemaVersion: 1`, ISO-8601 dates, `dailyGoalMl`, `CustomContainer`s, `WaterLog`s) and `importJSONBackup(...)` (`BackupImportResult`: validates `> 0 && <= 5000 ml` and non-empty container names, merges missing containers by `id` / case-insensitive `presetKey` and missing logs by `id` without overwriting existing records, and refreshes widgets).
- **`DataBackupView.swift`:** Linked from both `Integrations` and `Data Management` in `SettingsView`, surfacing iCloud Sync controls/status, `.fileExporter` + `ShareLink` for CSV/JSON export, and `.fileImporter` for duplicate-free JSON backup restore.

---

## 4G. Dual Volume Units (`HydrationVolumeFormatter.swift`)

- **Canonical `ml` Single Source of Truth:** All SwiftData entities (`WaterLog.amountMl`, `CustomContainer.amountMl`), `HydrationCalculator` bounds (`1...5000 ml` / `500...5000 ml`), `WatchSyncPayload` volumes, `HealthKitService` (`HKUnit.literUnit(with: .milli)`), intelligence engines, and `DataExportService` remain stored and computed strictly in milliliters (`ml`) so switching units never mutates or introduces rounding drift into historical data.
- **Preferences & Resolution (`VolumeUnitPreference`, `VolumeDisplayUnit`, `IntakeInputUnit`):** Defaults to `.automatic` (resolving `.us` locales to `.fluidOuncesUS` and metric locales to `.metric` `ml`/`L`), with manual overrides (`.metric`, `.milliliters`, `.fluidOuncesUS`) selectable in both iOS `SettingsView` and Watch `WatchSettingsView` and synced bi-directionally via `WatchSyncPayload` (`preferredVolumeUnit`, `preferredVolumeUnitUpdatedAt`, `PendingSyncOperation.preferredVolumeUnit`).
- **Exact Conversions & Natural `fl oz` Inputs:** Uses US `mlPerUSFluidOunce = 29.5735295625`, exposes `HydrationVolumeFormatter.format` / `displayParts` / `formatPair`, preserves deterministic metric `WaterLog.formattedAmount` while adding unit-aware `WaterLog.formattedAmount(preference:locale:)`, and adapts sliders/Digital Crown/presets (`2...100 fl oz` step `0.5`, deltas `-4/-2/+2/+4/+8 fl oz`, daily goal `17...169 fl oz` step `1`, presets `50/64/80/100 fl oz` clamped to `500...5000 ml`).

---

## 5. Components & UI Design System

### 5.1 Reusable Components
1. **`ProgressRingView.swift`**
   - Implements a dynamic circular progress arc using `Circle().trim(from: 0, to: progress)`.
   - Smooth spring animation curves (`.spring(response: 0.6, dampingFraction: 0.75)`).
   - Dynamic tint based on progress: transitioning from cyan (`#00BCD4`) to ocean blue (`#0288D1`) and emerald green (`#4CAF50`) on goal completion.

2. **`QuickAddButton.swift`**
   - High-contrast rounded capsule button with volume label and container icon.
   - Built-in sensory feedback using `.sensoryFeedback(.impact(weight: .light), trigger: tapCount)`.

3. **`CustomIntakeSheet.swift`**
   - Unified modal sheet for both logging new entries and editing existing `WaterLog` records (showing read-only `IntakeSource` and `updatedAt` metadata in edit mode).
   - `Slider` (`50...3000 ml`) with quick adjustment pills (`-100`, `-50`, `+50`, `+100`, `+250`), persisted `CustomContainer` / `ContainerPreset` selector, and retroactive `DatePicker`.

4. **`HydrationInsightCard.swift`**
   - Compact, calm card on `ContentView` presenting `PaceEvaluation` badge, `expectedMl` + delta, elapsed time since last intake, conditional `GoalPrediction` ETA, and non-pressuring guidance.

### 5.2 Color Palette & Assets (`Hydro/Theme/HydroTheme.swift`)
- **Brand Colors:** `Color.hydroCyan`, `Color.hydroBlue`, `Color.hydroTeal`, `Color.hydroSuccess`, `Color.hydroRingColors(isGoalReached:)`, and `Color(hydroHex:)`.
- **Cross-Platform Backgrounds:** `Color.appBackground`, `Color.secondaryAppBackground`, `Color.tertiaryAppBackground`, and `Color.tertiaryAppFill` adapting automatically across UIKit (iOS), AppKit (macOS), and watchOS.

---

## 6. UX Design Decisions

### 6.1 Thumb-Zone Optimization
All primary actions (quick-add buttons, custom logging sheet trigger, and delete gestures) are positioned in the bottom 60% of the display, minimizing reach strain on large form factor devices (iPhone Pro Max / Plus).

### 6.2 Instant Gratification & Feedback
- Logging an entry immediately updates the progress ring with an elastic spring animation.
- Haptic pulses confirm logging actions without requiring visual confirmation.
- Crossing the 100% threshold triggers a celebratory confetti/badge animation with success haptics (`.sensoryFeedback(.success, trigger: goalMet)`).

### 6.3 Accessibility & Inclusivity
- **VoiceOver:** Every interactive element has descriptive accessibility labels (e.g., `"Add 250 milliliters, glass container"`).
- **Dynamic Type:** All labels and headers scale gracefully with user font size settings.
- **Audio Graphs / Charts Accessibility:** The Swift Charts 7-day history provides native accessibility representations for screen readers.

---

## 7. Date Handling & Aggregation Logic

### 7.1 "Today" Boundaries
Hydration tracking is daily-bound based on the user's current calendar and timezone:
```swift
extension Calendar {
    static var userCalendar: Calendar {
        var cal = Calendar.current
        cal.locale = .autoupdatingCurrent
        return cal
    }
}
```
Queries filter or group logs between:
- `startOfDay = calendar.startOfDay(for: Date.now)`
- `endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!`

### 7.2 7-Day Window Aggregation
For historical charting:
- Generate 7 date bins ending on `startOfDay(for: Date.now)`.
- Group `WaterLog` entries by `calendar.startOfDay(for: log.timestamp)`.
- Sum `amountMl` per bin, populating empty days with `0.0 ml` to maintain chart continuity.

---

## 8. Build, Compilation & Verification

### 8.1 Requirements
- macOS 14.0+ (Sonoma or later)
- Xcode 15.0+ or Xcode 16+
- Swift 5.9+ / Swift 6.0
- Targets: iOS 17.0+ (iPhone), watchOS 10.0+ (Apple Watch)

### 8.2 Build Commands
```bash
# Build the iOS app (embeds HydroWatch & HydroWidget)
xcodebuild \
  -project Hydro.xcodeproj \
  -scheme Hydro \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  clean build

# Build the watchOS app (embeds HydroWatchWidget) and Watch Widget extension
xcodebuild \
  -project Hydro.xcodeproj \
  -scheme HydroWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 10 (46mm)' \
  clean build

xcodebuild \
  -project Hydro.xcodeproj \
  -scheme HydroWatchWidget \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 10 (46mm)' \
  build

# Run unit tests via SPM or xcodebuild
swift test

xcodebuild \
  -project Hydro.xcodeproj \
  -scheme HydroTests \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  test
```

### 8.3 Quality Verification Criteria
- 0 compiler errors, 0 compiler warnings.
- 100% pass rate across all unit tests in `HydroTests/`.
- In-memory `ModelContainer` configured for fast, isolated test execution.

---

## 9. Future Extensibility Roadmap

1. **Interactive Live Activities:** Dynamic Island progress tracking throughout the active day *(post-backlog item)*.
