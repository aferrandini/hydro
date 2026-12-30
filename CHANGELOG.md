# Changelog

All notable changes to the Hydro project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

---

## [1.7.1] - 2026-12-30

### Fixed
- **App Store Connect `ITMS-90626` (`HydroWatchIntents.swift`, `Localizable.xcstrings`)**: Removed `"Apple Watch"` from `LogWatch250MlIntent.description` (`"Adds a 250 ml glass of water from the Smart Stack."` / `"Añade un vaso de 250 ml de agua desde la pila inteligente."`) so App Store validation no longer rejects the App Intent description for containing `"apple"`.

---

## [1.7.0] - 2026-12-15

### Added
- **Dual Volume Units (`ml` / `L` / `fl oz`) & StandBy / Night Mode Widget Optimization (`HydrationVolumeFormatter`, `HydroWidgetView`, `HydroAppIntents`, Backlog P5)**:
  - Added `Hydro/Services/HydrationVolumeFormatter.swift` (`VolumeUnitPreference`, `VolumeDisplayUnit`, `IntakeInputUnit`, exact `mlPerUSFluidOunce = 29.5735295625`, `Auto (System)` locale resolution, natural `fl oz` intake/goal bounds & presets, and VoiceOver accessible phrases) while keeping all persisted `WaterLog`/`CustomContainer`/Sync/`HealthKit`/`DataExportService` values canonically in `ml` and preserving metric `WaterLog.formattedAmount`.
  - Synced `preferredVolumeUnit` across `HydroWidgetStore.sharedPreferenceKeys` (29 keys total), `WatchSyncPayload` (`preferredVolumeUnit`, `preferredVolumeUnitUpdatedAt`, `PendingSyncOperation.preferredVolumeUnit`), and `WatchSyncManager` / `WatchSyncMerger` with LWW timestamps and legacy payload compatibility.
  - Updated all iOS & watchOS UI surfaces (`SettingsView`, `WatchSettingsView`, `CustomIntakeSheet`, `WatchCustomIntakeView`, `ContainersManagementView`, `QuickAddButton`, `ProgressRingView`, `ContentView`, `HydrationInsightCard`, `AdaptiveGoalSettingsView`, `HabitLearningInfoView`, `HistoryView`, `HistoryCalendarCard`, `HourlyDistributionCard`, `WatchContentView`, `WatchLogsView`, `HydroWatchWidgetView`), added optional `VolumeInputUnitAppEnum` to `LogCustomWaterIntent` + unit-aware Siri speech in `HydroAppIntents.swift`, and optimized `HydroWidgetView.swift` + `WaterGlassView.swift` for StandBy / Night Mode (`widgetRenderingMode`, `showsWidgetContainerBackground`, `.widgetAccentable()`, `.monospacedDigit()`).
  - Added `en` + `es` translations (`521` total catalog entries in `Hydro/Localizable.xcstrings`) and `HydroTests/UnitSupportTests.swift` (`123/123` passing tests across `21` suites).

---

## [1.6.0] - 2026-12-15

### Added
- **CSV/JSON Export, JSON Backup Restore & Opt-In iCloud CloudKit Sync (`DataExportService`, `CloudKitSyncService`, `DataBackupView`, Backlog P4)**:
  - Added property-level defaults to all non-optional attributes in `WaterLog` and `CustomContainer` (zero `@Attribute(.unique)`, preserving `HydroSchemaV2`), added `iCloud.com.ferrandini.hydro.app` CloudKit entitlements in `Hydro/Hydro.entitlements` and `"remote-notification"` in `Hydro/Info.plist`, and updated `HydroModelContainerFactory` (`cloudKitSyncEnabled: Bool = false`, `canAttemptCloudKitInCurrentProcess`, returning `(container, loadError, didFallbackFromCloudKit)`) so CloudKit failures automatically fall back to `.none` on the exact same `Hydro.store` disk URL without data loss.
  - Added `Hydro/Sync/CloudKitSyncService.swift` (`CloudKitAccountState`, `CloudKitClientProtocol`, `SystemCloudKitClient` / `NoopCloudKitClient`, `hydro.icloud.syncEnabled.v1` added to `HydroWidgetStore.sharedPreferenceKeys`, `requiresRestartToApply`, `didFallbackToLocalStore`, passive `NSPersistentStoreRemoteChangeNotification` widget refresh) wired in `HydroApp.swift`.
  - Added `Hydro/Services/DataExportService.swift` (`ExportTimeRange`, `HydroBackupDocument`, `BackupImportResult`, RFC 4180 CSV export with formula-injection neutralization for leading `=`, `+`, `-`, `@`, `\t`, `\r`, JSON export, duplicate-free `importJSONBackup` validating `> 0 && <= 5000 ml`, and `HydroExportDocument` `FileDocument`) plus `Hydro/Views/DataBackupView.swift` linked from `SettingsView` (`Integrations` & `Data Management`).
  - Added 37 `en` + `es` catalog entries (`479` total entries in `Hydro/Localizable.xcstrings`) and `HydroTests/DataExportAndCloudKitTests.swift` (`MockCloudKitClient` + 6 tests; `115/115` passing tests across `20` suites).

---

## [1.5.0] - 2026-12-15

### Added
- **Opt-In Adaptive Daily Goal by Workouts & Weather (`AdaptiveGoalEngine`, `WeatherContextService`, `AdaptiveGoalCoordinator`, Backlog P3)**:
  - Added pure deterministic `Hydro/Intelligence/AdaptiveGoalEngine.swift` (`WorkoutActivitySample`, `DailyWeatherSnapshot`, `AdaptiveGoalConfig`, `AdaptiveDailyGoalState`, `AdaptiveGoalEvaluation`): calculates `50 ml`-rounded supplements (~`400 ml/h` baseline workouts scaling up to `1.25x` above `7 kcal/min`; `<25 / 25..<30 / 30..<35 / >=35 °C` heat tiers plus `+100 ml` when `>= 26 °C` & humidity `>= 70%`), enforces a `+1,000 ml` combined daily cap and `5,000 ml` global cap, and resets automatically at calendar midnight `00:00`.
  - Extended `Hydro/HealthKit/HealthKitService.swift` (`HealthKitClientProtocol` workout authorization/fetch via `HKWorkoutType` & `totalEnergyBurned` in `SystemHealthKitClient` / `NoopHealthKitClient`) and added `Hydro/Intelligence/WeatherContextService.swift` (`WeatherClientProtocol`, `SystemWeatherClient` using `WeatherKit` + `CoreLocation` `kCLLocationAccuracyKilometer`, `NoopWeatherClient`) with strict opt-in (zero prompts on launch) and graceful offline/denied fallback.
  - Added `Hydro/Intelligence/AdaptiveGoalCoordinator.swift` (60-minute `hydro.adaptiveGoal.weatherCache.v1` cache, Apply/Dismiss/Auto-Apply actions), updated `Hydro/WidgetShared/HydroWidgetData.swift` (`sharedPreferenceKeys` + `baseDailyGoalMl` / `effectiveDailyGoalMl(referenceDate:)`), and wired `effectiveDailyGoalMl` across `ContentView.swift`, `HydrationInsightCard.swift`, `ReminderNotificationManager.swift`, `HydroWidget`, Siri `AppIntents`, and `HydroApp.swift` without mutating the user's base `dailyGoalMl`.
  - Added `Hydro/Views/AdaptiveGoalSettingsView.swift` (linked under `Intelligence` in `SettingsView.swift`), `com.apple.developer.weatherkit` in `Hydro/Hydro.entitlements`, bilingual `NSLocationWhenInUseUsageDescription` in `Info.plist` / `InfoPlist.strings`, 37 `en`+`es` catalog entries (`442` total entries in `Hydro/Localizable.xcstrings`), and `HydroTests/AdaptiveGoalEngineTests.swift` (`MockWeatherClient` + 7 P3 tests; `109/109` passing tests across `19` suites).

---

## [1.4.0] - 2026-12-12

### Added
- **Authoritative `CustomContainer` Catalog Sync (`iPhone → Apple Watch`, Backlog P2)**:
  - Extended `Hydro/Sync/WatchSyncPayload.swift` with `WatchCustomContainerDTO`, `PendingSyncOperation.containerCatalog(containers:updatedAt:)`, backward-compatible optional `containers` and `containersUpdatedAt` fields on `WatchSyncPayload`, `WatchSyncDateCodec` (preserving fractional ISO-8601 seconds while still decoding legacy timestamps), `WatchSyncMerger.ContainerMergeResult`, and `WatchSyncMerger.mergeContainers(...)` (monotonic timestamp guard, `UUID` then case-insensitive `presetKey` matching/re-keying, authoritative add/update/remove while leaving historical `WaterLog` entries untouched).
  - Updated `Hydro/Sync/WatchSyncManager.swift`, `Hydro/WidgetShared/HydroWidgetData.swift` (`"hydro.watchsync.containersUpdatedAt.v1"` added to `sharedPreferenceKeys`), and `Hydro/Services/HydrationService.swift` so iOS container mutations (`createContainer`, `updateContainer`, `deleteContainer`, `setContainerActive`, `reorderContainers`) broadcast and queue the catalog to Watch while Watch never overwrites iPhone (`appliesRemoteContainerCatalog` enabled on watchOS).
  - Updated `HydroWatch/Views/WatchContentView.swift` (renders synced `activeContainers` in `sortOrder`, keeping `+250 ml` / `+500 ml` strictly as empty-catalog fallback), `HydroWatch/Views/WatchCustomIntakeView.swift`, and `HydroWatch/Views/WatchSettingsView.swift` (`Active Containers` row + Spanish translation in `Hydro/Localizable.xcstrings`).
  - Added `HydroTests/ContainerSyncTests.swift` covering legacy/modern payload decoding, `containerCatalog` offline coalescing, `presetKey` deduplication/updates/deletes, stale-timestamp guards, end-to-end `HydrationService` → `WatchSyncManager` → Watch `ModelContext` sync, and Spanish localization (`102/102` tests across `18` suites).

---

## [1.3.0] - 2026-12-12

### Added
- **Apple Watch Complications & Interactive Smart Stack Widget (`HydroWatchWidget/`, `Hydro/Intents/HydroWatchIntents.swift`, Backlog P1)**:
  - Added watchOS 10+ WidgetKit extension target `HydroWatchWidget` (`HydroWatchWidget.swift`, `HydroWatchWidgetView.swift`, `HydroWatchWidget.entitlements`, `Info.plist`) embedded into `HydroWatch`, supporting informational Watch Face complications (`.accessoryCircular`, `.accessoryCorner`, `.accessoryInline`) and an interactive Smart Stack card (`.accessoryRectangular`) with a fixed `+250 ml` quick-add `Button(intent: LogWatch250MlIntent())` and automatic `00:00` midnight rollover entries (`HydroWatchTimelineProvider`).
  - Added `Hydro/Intents/HydroWatchIntents.swift` (`WatchWidgetExecutor.logQuick250Ml`, `LogWatch250MlIntent`), `IntakeSource.watchWidget` (`"watch_widget"`), `HydroWidgetStore.watchWidgetKind` (`"HydroWatchProgressWidget"`), and `WatchSyncPendingStore` (`Hydro/Sync/WatchSyncPayload.swift`) so Smart Stack `+250 ml` entries persist into the Watch's shared App Group `Hydro.store`, refresh Watch complications, and enqueue `PendingSyncOperation.upsert` into shared `UserDefaults` for duplicate-free iPhone sync via `WatchSyncManager`.
  - Enabled App Group `group.com.ferrandini.hydro.app` in `HydroWatch/HydroWatch.entitlements`, extended `HydroModelContainerFactory.makeSharedAppContainer` to `#if os(iOS) || os(watchOS)` so Watch migrates any pre-existing Watch `default.store` non-destructively into `Hydro.store`, and aligned `HydroWatchApp.swift` + `WatchSyncManager.swift` on `HydroWidgetStore.sharedDefaults()`.
  - Added `HydroTests/WatchWidgetAndComplicationsTests.swift` and localized Watch complication + `watchWidget` strings (`404` catalog entries in `Hydro/Localizable.xcstrings`, `97/97` passing tests across `17` suites).

---

## [1.2.0] - 2026-12-11

### Added
- **Habit Learning Transparency Screen (`Hydro/Views/HabitLearningInfoView.swift`, `Hydro/Views/SettingsView.swift`)**:
  - Added a `"How Learning Works"` navigation row inside the Intelligence settings section, shown only when `Smart Hydration Insights` (`smartInsightsEnabled`) is enabled.
  - Added `HabitLearningInfoView` detailing the user's live confidence level (`confidence`, `confidenceScore`, active days/entries counters, and tier thresholds), learned profile metrics, 60-day statistical learning mechanics, data inputs used (timestamps, ml volumes, daily goal, active schedule), and 100% on-device privacy guarantees with full English and Spanish translations.

---

## [1.1.0] - 2026-12-11

### Added
- **Animated Launch Splash Screen (`Hydro/Views/SplashScreenView.swift`, `Hydro/HydroApp.swift`)**:
  - Added `SplashScreenView` featuring a falling water droplet, concentric expanding water ripples, dual-layer filling liquid wave animation inside the Hydro emblem, localized brand typography, tap-to-skip support, `accessibilityReduceMotion` support, and seamless transition into `MainTabView`.

### Changed
- **Motion-Reactive Liquid Progress Ring (`Hydro/Components/ProgressRingView.swift`, `Hydro/Components/WaterMotionController.swift`)**:
  - Upgraded `ProgressRingView` with a dual-layer animated water simulation (`LiquidWaterFillView`) inside the central ring whose fill level rises with daily hydration progress (`clampedProgress`), displays animated wave crests and rising micro-bubbles, and preserves center typography legibility in Light and Dark Mode via a soft radial scrim.
  - Added `WaterMotionPhysics` and `WaterMotionObserver` using `CoreMotion` (`CMMotionManager`) on iOS to tilt the water level with gravity orientation (including interface orientation mapping, upright/flat deadzone stabilization, and smooth damping) and drive gentle damped-spring sloshing and wave agitation from device movement while filtering subtle hand micro-tremors, respecting `accessibilityReduceMotion` and scene lifecycle.
- **Motion Physics Unit Tests (`HydroTests/WaterMotionPhysicsTests.swift`)**:
  - Added unit tests covering upright gravity, left/right tilting, flat-table relaxation, movement slosh excitation/decay, micro-tremor deadzone filtering, phase monotonicity during decay, and interface orientation vector mapping.

### Fixed
- **Liquid Wave Phase Spike on Motion Decay (`Hydro/Components/ProgressRingView.swift`, `Hydro/Components/WaterMotionController.swift`)**:
  - Replaced `timeIntervalSinceReferenceDate * (baseSpeed + k * waveEnergy)` phase modulation (which caused rapid phase acceleration whenever `waveEnergy` changed or decayed at rest) with constant-speed elapsed-time base ripples plus incremental `dt`-integrated `agitationPhase` in `WaterMotionPhysics`.

---

## [2.0.0] - 2026-12-09 (Hydro 2.0 Release — Phase 7 Final QA)

### Summary
Finalizes **Hydro 2.0** across Fases 0–7 (`86/86` tests across `15` suites in `swift test`, clean `xcodebuild` builds across `Hydro`, `HydroWidget`, `HydroWatch`, and `HydroTests`, and full `en`/`es` localization with `363` keys). See `HYDRO_2_FINAL_REPORT.md` for full architecture, QA evidence, and physical-hardware test caveats.

### Added
- **Automatic Startup Legacy Data Incorporation (`Hydro/Models/HydroSchema.swift`, `Hydro/WidgetShared/HydroWidgetData.swift`, `Hydro/HydroApp.swift`)**:
  - Extended `HydroModelContainerFactory` so app launch non-destructively incorporates data from prior versions across all upgrade paths: scans **both** `<AppGroup>/Library/Application Support/` (`default.store` + other non-`Hydro.store`/`.v1backup` `*.store` files, prioritized first for App-Group-era `ModelConfiguration(groupContainer: .automatic)` installs) and sandbox `Application Support/` (`default.store`, `<BundleID>/default.store`, etc.), copies on first migration (`migrateLegacyStoreIfNeeded`), merges remaining stores via `incorporateAllLegacyStoresIfNeeded` (idempotent marker `hydro.legacyStore.incorporated.v2.<base64Path>`, `UUID`/`presetKey` deduplication, `ios_app` default `source`), replays uncommitted `-wal` frames on a disposable temp copy (`SQLITE_OPEN_READWRITE` + `PRAGMA wal_checkpoint(TRUNCATE);` in `readLegacyRowsViaSQLite` whenever `makeContainer` fails or returns `0` logs), and rescues unversioned stores into `.v1backup` before rebuilding a clean `HydroSchemaV2` store (`makeAppContainer`).
  - Expanded `HydroWidgetStore.sharedPreferenceKeys` to 19 keys with per-key non-destructive migration (`migrateSharedPreferencesIfNeeded`, copying missing keys even if `hydro.sharedPreferences.migrated.v1` was already set), passed `HydroWidgetStore.sharedDefaults()` explicitly into `makeSharedAppContainer(defaults:)`, and updated `HydroApp.init()` to force-refresh `HydroWidgetSnapshot` right after startup container setup and container seeding.
  - Added 6 regression tests in `HydroTests/HydroMigrationTests.swift` covering App Group + sandbox `legacyCandidateStoreURLs` discovery filtering, uncommitted `-wal` App Group `default.store` recovery into an existing `Hydro.store`, unversioned `SQLite3` fallback + `.v1backup` recovery, widget snapshot refresh, and per-key `UserDefaults` migration (`86/86` passing tests across `15` suites).
- **Phase 7 Edge-Case Test Suite (`HydroTests/Phase7EdgeCaseTests.swift`)**:
  - Added automated regression coverage for DST transitions (`23h` spring-forward and `25h` fall-back days in `Europe/Madrid`), midnight day rollover (`23:59` → `00:01`) across `HydrationService` / `HydroWidgetSnapshot` / `ReminderEngine`, and full SQLite + `UserDefaults` persistence across simulated app restarts (`WaterLog`, `CustomContainer`, `ReminderPreferencesStore`, `WatchSyncManager` pending queue, and `HealthKitSyncLedger`).
- **Final QA Report (`HYDRO_2_FINAL_REPORT.md`)**:
  - Added comprehensive Spanish final report detailing implemented features, final architecture, verified checks, Phase 7 fixes, known risks, and manual physical-device verification checklist.

### Fixed
- **DST Wall-Clock Accuracy (`HydrationPaceEngine.swift`, `ReminderNotificationManager.swift`)**: Switched hour calculations (`hourDate`, `pauseForToday`) from `.hour` duration addition to `calendar.date(bySettingHour:minute:second:of:)` so active windows and next-day resume times remain exact on 23h and 25h DST days.
- **Overnight Schedules (`SettingsView.swift`)**: Expanded `Day Starts` and `Day Ends` pickers to `0..<24` and removed `startHour < endHour` clamping so overnight schedules (`22:00...06:00`) stay intact.
- **Strict Concurrency Cleanup (`HydroSchema.swift`, `HydroAppIntents.swift`, `HydrationService.swift`, `HealthKitService.swift`, `ReminderNotificationManager.swift`)**: Converted static schema/intent metadata to immutable `static let` / computed `static var` and secured `NotificationCenter` observer tokens (`nonisolated(unsafe)`), eliminating all `#MutableGlobalVariable` and `deinit` concurrency warnings under `-strict-concurrency=complete`.

---

## [2.0.0-alpha.6] - 2026-12-09 (Phase 6: Apple Watch Offline Sync & HealthKit)

### Added
- **Apple Watch Offline Queue & Conflict Resolution (`Hydro/Sync/WatchSyncPayload.swift`, `Hydro/Sync/WatchSyncManager.swift`, `HydroWatch/`)**:
  - Added persisted `PendingSyncOperation` queue (`hydro.watchsync.pendingOps.v1`) with per-UUID coalescing (`coalescingPendingOperations`), `@Published pendingOperationsCount`, automatic flush on activation/reachability/`syncFullState()`, and timestamped `WatchSyncMerger` conflict resolution (`incomingUpdatedAt > existingUpdatedAt`, tombstone timestamp guards).
  - Updated `WatchContentView.swift` to display remaining ml (`"X ml left"` / `"Goal Reached!"`) and guarantee one-tap `+250 ml` and `+500 ml` quick-adds alongside custom containers and Digital Crown intake; updated `WatchSettingsView.swift` to show live `Pending Queue` count and flush pending operations on `"Sync Now"`.
- **Opt-In Apple HealthKit (`dietaryWater`) Integration (`Hydro/HealthKit/HealthKitService.swift`, `Hydro/Views/HealthKitSettingsView.swift`)**:
  - Added `IntakeSource.healthKitExternal` (`"healthkit_external"`), testable `HealthKitClientProtocol` (`SystemHealthKitClient` & `NoopHealthKitClient`), `HealthKitPermissionStatus`, `HealthKitAuthorizationSummary`, and `HealthKitSyncLedger`.
  - Added strictly opt-in `HealthKitService` (`isHealthKitEnabled = false` by default — never prompts without user action) with separate read/write status visibility, graceful denied/unavailable fallback, `HKMetadataKeySyncIdentifier` (`"hydro.waterlog.<uuid>"`) + `HKMetadataKeySyncVersion` + `HydroOrigin` loop prevention, and deduplicated external sample import.
  - Added `HealthKitSettingsView.swift` and wired live `Apple Health` status + Watch `pendingOperationsCount` badge into `SettingsView.swift` Integrations and `HydroApp.swift`.
- **Privacy Entitlements, Localization & Unit Tests**:
  - Added `com.apple.developer.healthkit` (`true`) to `Hydro/Hydro.entitlements`, `NSHealthShareUsageDescription` / `NSHealthUpdateUsageDescription` to `Hydro/Info.plist`, and localized `Hydro/en.lproj/InfoPlist.strings` and `Hydro/es.lproj/InfoPlist.strings`.
  - Expanded `Hydro/Localizable.xcstrings` to 363 keys (`en` + `es` + plurals) and added `HydroTests/HealthKitAndWatchSyncTests.swift` (76/76 passing tests across 14 suites).

---

## [2.0.0-alpha.5] - 2026-12-09 (Phase 5: Interactive Widgets & Siri Shortcuts)

### Added
- **Shared App Group SwiftData Store & Preferences (`Hydro/Models/HydroSchema.swift`, `Hydro/WidgetShared/HydroWidgetData.swift`)**:
  - Added `HydroModelContainerFactory.sharedStoreURL()`, `legacyDefaultStoreURL()`, non-destructive `migrateLegacyStoreIfNeeded(from:to:)` (copying `.store` + `-wal`/`-shm` sidecars), and `makeSharedAppContainer()` so the iOS app, `HydroWidget`, and Siri `AppIntents` share `group.com.ferrandini.hydro.app` (`Hydro.store`).
  - Added one-time App Group `UserDefaults` preference migration (`migrateSharedPreferencesIfNeeded`) and `.defaultAppStorage(...)` wiring across `HydroApp`, `WatchSyncManager`, and `ReminderNotificationManager`.
  - Added `IntakeSource.siri` (`"siri_shortcut"`) in `HydrationCalculator.swift`.
- **Enriched Widget Snapshot & Interactive Home/Lock Screen Widgets (`HydroWidget/`)**:
  - Extended `HydroWidgetSnapshot` with backward-compatible `Codable` decoding, `WidgetLogSummary` (`lastLog`, `recentLogs` up to 3), `paceStatus`, `expectedMl`, `deltaMl`, midnight reset helpers, and budget-conscious `HydroWidgetStore.reloadWidgets(force:)`.
  - Updated `HydroTimelineProvider` to read live shared SwiftData entries via `HydrationService` and upgraded `HydroProgressWidget` to support `.systemSmall`, `.systemMedium` (with `lastLog`), `.systemLarge` (`WaterGlassView`, pace insight, up to 3 recent logs, and interactive `+250 ml` / `+500 ml` / `+750 ml` `Button(intent:)` quick-adds), plus Lock Screen `.accessoryCircular`, `.accessoryRectangular`, and `.accessoryInline`.
- **App Intents & Spanish Siri Shortcuts (`Hydro/Intents/`, `Hydro/*.lproj/AppShortcuts.strings`)**:
  - Added `HydroIntentExecutor`, `ContainerPresetAppEnum`, `LogWaterAmountIntent`, `Log250MlIntent`, `Log500MlIntent`, `Log750MlIntent`, `LogCustomWaterIntent`, `GetHydrationProgressIntent`, and `GetRemainingWaterIntent` backed by `HydrationService`.
  - Added `HydroShortcutsProvider` (`AppShortcutsProvider`) registering 5 shortcuts with Spanish (`es`) and English (`en`) phrases via `AppShortcuts.strings`.
- **Tests, Project Config & Localization**:
  - Updated `SettingsView` Integrations section with live `Siri & Shortcuts` status, expanded `Hydro/Localizable.xcstrings` to 334 keys, configured `HYDRO_WIDGET_EXTENSION` on `HydroWidget` in `Hydro.xcodeproj/project.pbxproj`, updated `Package.swift` excludes (`en.lproj`, `es.lproj`), and added `HydroTests/WidgetAndIntentsTests.swift` (70/70 passing tests across 13 suites).

---

## [2.0.0-alpha.4] - 2026-12-09 (Phase 4: UX/UI Evolution)

### Added
- **Extended Statistics Horizon & Monthly Calendar Grid (`Hydro/Intelligence/StatisticsEngine.swift`)**:
  - Added `HistoryTimeRange` (`.sevenDays`, `.thirtyDays`, `.twelveMonths`), `MonthStatistics`, `CalendarDayCell`, `last12Months`, `yearlyComparison`, and `calendarMonthGrid(for:logs:dailyGoalMl:referenceDate:calendar:)`.
- **Interactive History Calendar & 24h Distribution (`Hydro/Components/HistoryCalendarCard.swift`, `HourlyDistributionCard.swift`)**:
  - Added `HistoryCalendarCard` with month navigation (`<` / `>`), localized weekday headers, accessible non-color day markers (`.goalMet` checkmark, `.belowGoal` droplet, `.noData` dash), and tap-to-inspect day detail pill.
  - Added `HourlyDistributionCard` rendering a 24-hour Swift Charts bar graph highlighting learned `peakHours` from `HabitLearningEngine`.
- **8-Section HIG Settings (`Hydro/Views/SettingsView.swift`)**:
  - Reorganized Settings into 8 structured sections: **Daily Goal**, **Schedules**, **Reminders**, **Containers**, **Intelligence** (`smartInsightsEnabled` toggle + live `HabitLearningEngine` confidence/peak hours), **Integrations** (live `HydroWidget` snapshot & `WatchSyncManager` status + honest *Planned* rows for HealthKit & Siri), **Privacy**, and **Data Management**.

### Changed
- **History & Today Accessibility / Dynamic Type (`ContentView.swift`, `HistoryView.swift`, `ProgressRingView.swift`, `QuickAddButton.swift`, `HydrationInsightCard.swift`)**:
  - Added `7D / 30D / 12M` segmented picker and adaptive Swift Charts views in `HistoryView`.
  - Added `@ScaledMetric` / `dynamicTypeSize.isAccessibilitySize` scaling in `ProgressRingView`, `>= 44×44 pt` hit targets across interactive buttons, full VoiceOver labels/values/hints, `@AppStorage("smartInsightsEnabled")` visibility control, and an inline `Containers` link in Today's Quick Log header.
- **Localization & Tests**:
  - Expanded `Hydro/Localizable.xcstrings` to 309 keys (`en` + `es` + plurals).
  - Added 12-month and calendar-grid tests in `HydroTests/IntelligenceEnginesTests.swift` (65/65 passing tests across 12 suites) and updated `Hydro.xcodeproj/project.pbxproj`.

---

## [2.0.0-alpha.3] - 2026-12-09 (Phase 3: Smart Adaptive Reminders)

### Added
- **Smart Reminder Configuration & History (`Hydro/Reminders/ReminderConfiguration.swift`)**:
  - Added `ReminderMode` (`.smart` / `.manual`), `ReminderConfiguration` (`isEnabled`, `mode`, `startHour`, `endHour`, `activeWeekdays`, `minimumIntervalMinutes` 30–180, `maxDailyNotifications` 1–12, `snoozeDurationMinutes` 15–120, `snoozedUntil`, `pausedUntil`), and `ReminderPreferencesStore` (`UserDefaults` persistence + 7-day dispatch timestamp log).
- **Adaptive Decision Engine (`Hydro/Reminders/ReminderEngine.swift`)**:
  - Added pure deterministic `ReminderEngine.evaluate(...)` combining intake recency, daily goal completion, `HydrationPaceEngine`, `HabitLearningEngine` (`typicalFirstIntakeMinutesFromMidnight`), active daytime/overnight hours, active weekdays, `minimumIntervalMinutes`, `maxDailyNotifications`, snooze/pause overrides, and authorization state (`.denied` / `.notDetermined`).
  - Suppresses smart notifications when ahead of pace (`.ahead`), cancels remaining alerts when `dailyGoalMl` is met, deduplicates managed identifiers (`hydro.smart.reminder.*` + legacy `hydro.hydration.reminder.*`), and uses calm, non-alarmist `en`/`es` copy.
- **Notification Coordinator & Background Refresh (`Hydro/Reminders/ReminderNotificationManager.swift`, `HydroApp.swift`, `Hydro/Info.plist`)**:
  - Added testable `NotificationCenterClient` protocol + `SystemNotificationCenterClient`.
  - Registered `UNNotificationCategory` (`HYDRO_HYDRATION_REMINDER`) with interactive actions: `+250 ml` (`HYDRO_ACTION_LOG_250` recording `IntakeSource.notificationAction`), `Snooze` (`HYDRO_ACTION_SNOOZE`), and `Pause today` (`HYDRO_ACTION_PAUSE_TODAY`).
  - Wired automatic re-evaluation on `HydrationService.didMutateLogsNotification`, `WatchSyncManager.didApplyRemoteChangesNotification`, app foregrounding, settings/goal updates, and iOS `BGAppRefreshTask` (`com.ferrandini.hydro.app.reminder-refresh`, registered in `Hydro/Info.plist` with `UIBackgroundModes: ["fetch"]`).
- **Reminder Settings UI, Localization & Unit Tests**:
  - Added `Hydro/Views/ReminderSettingsView.swift` (mode picker, start/end hours, Mon–Sun weekday chips, min interval, max daily, snooze duration, snooze/pause/resume quick actions, and live next-reminder/skip preview) linked from `SettingsView.swift`.
  - Expanded `Hydro/Localizable.xcstrings` to 241 keys (`en` + `es` + plurals).
  - Added `HydroTests/ReminderEngineTests.swift` (with `MockNotificationCenterClient`) preserving all 5 existing `ReminderSchedulerTests` and bringing total coverage to 63 passing tests across 12 suites.

---

## [2.0.0-alpha.2] - 2026-12-09 (Phase 2: Local Intelligence Engine)

### Added
- **Pure Value-Type Bridge (`Hydro/Intelligence/HydrationLogSample.swift`)**:
  - Added `HydrationLogSample` (`id`, `timestamp`, `amountMl`, `containerType`, `source`, `init(from: WaterLog)`) and `IntelligenceConfidence` (`.insufficient`, `.low`, `.medium`, `.high`) so all intelligence engines run deterministically without SwiftData `ModelContext`.
- **Local Deterministic Intelligence Engines (`Hydro/Intelligence/`)**:
  - `HydrationPaceEngine.swift`: Evaluates actual vs. expected intake (`expectedMl = dailyGoalMl * elapsedActiveTime / totalActiveDuration`) across both daytime (`08:00...22:00`) and overnight wrap-around (`22:00...06:00`) windows respecting `calendar.timeZone`, using `PaceThresholds` (`+10%`, `-10%`, `-25%`, `minimumComparisonBaselineMl = 150.0`) to classify `.ahead`, `.onTrack`, `.slightlyBehind`, and `.behind`.
  - `HabitLearningEngine.swift`: Statistical local analyzer (`minActiveDays = 5`, `minTotalLogs = 10`, `lookbackDays = 60`, `emaAlpha = 0.30`) computing typical first intake time (median), `DaySlot` distribution, 24h hourly averages, top 3 `peakHours`, average/median same-day intervals, weekday vs. weekend averages/deltas, EMA daily intake, and `confidenceScore` (`0.6 * dayCoverage + 0.4 * logDensity`) with strict `.insufficient` guards.
  - `GoalPredictionEngine.swift`: Forecasts calm daily goal completion (`GoalPredictionStatus`: `.goalAlreadyReached`, `.predicted`, `.outsideActiveWindow`, `.insufficientData`) blending today's observed pace (`0.65` weight with `>= 3` logs, else `0.45`) with learned hourly habit rates inside the active window, strictly refusing to guess when data is insufficient and never pressuring rapid intake.
  - `StatisticsEngine.swift`: Centralizes 7-day and 30-day rolling summaries, active-day average (`averageMlPerActiveDay`), active-day goal compliance (`compliancePercentage`), `currentStreakDays`, `bestStreakDays`, `PeriodComparison` deltas (7d vs prior 7d, 30d vs prior 30d), 24h distribution, and explicit `DayCompletionStatus` distinguishing `.noData` from `.belowGoal` and `.goalMet`.
- **Today Insight Card, History Refactor & Localization**:
  - Added `Hydro/Components/HydrationInsightCard.swift` and integrated it into `ContentView.swift` (with a 60-day scoped `@Query` and `@AppStorage("reminderStartHour")` / `"reminderEndHour"` active window), displaying pace status, expected intake + delta, elapsed time since last intake, conditional ETA (only when `.predicted`), and calm guidance.
  - Refactored `HistoryView.swift` to consume `StatisticsEngine` (compliance rate, streaks, 7d/30d trend comparisons, and visual distinction of `.noData` days vs. `.belowGoal`).
  - Expanded `Hydro/Localizable.xcstrings` to 198 keys with complete `en` + `es` translations and plurals.
  - Added `HydroTests/IntelligenceEnginesTests.swift` (9 comprehensive tests) and updated `Hydro.xcodeproj/project.pbxproj`, bringing the suite to 57 passing tests across 11 suites.

---

## [2.0.0-alpha.1] - 2026-12-09 (Phase 1: Core Consolidation)

### Added
- **Versioned SwiftData Schema & Safe Migration (`Hydro/Models/HydroSchema.swift`)**:
  - Added `HydroSchemaV1` (preserving legacy `WaterLog` verbatim), `HydroSchemaV2`, and `HydroMigrationPlan` (`V1 -> V2` lightweight migration) ensuring zero data loss on existing stores.
  - Added `HydroModelContainerFactory` (`makeContainer`, `makeAppContainer`) replacing fatal `try! ModelContainer(...)` calls in `HydroApp.swift` and `HydroWatchApp.swift`.
- **Custom Containers (`Hydro/Models/CustomContainer.swift`, `Hydro/Views/ContainersManagementView.swift`)**:
  - Added `@Model final class CustomContainer` (`id`, `name`, `amountMl`, `icon`, `colorHex`, `sortOrder`, `isActive`, `presetKey`) with idempotent first-launch seeding (`Glass` 250 ml, `Bottle` 500 ml, `Flask` 750 ml, `Mug` 350 ml).
  - Added `ContainersManagementView` in Settings to create, edit, activate/deactivate, reorder (`.onMove`), and delete custom containers with confirmation alerts.
- **Centralized Domain & Persistence Layer (`Hydro/Services/`)**:
  - `HydrationCalculator.swift`: Added shared pure calculations (`totalIntake`, `progress`, `clampedProgress`, `percentage`, `remainingMl`, `isGoalMet`, `weeklySummary`, `groupedLogsByDay`), `IntakeSource` enum, and `HydrationValidationError` (`> 0`, `<= 5000`, finite).
  - `HydrationService.swift`: Added `@MainActor` service centralizing log creation, editing (`updateLog`), single/batch/full deletion, custom container CRUD, widget snapshot refreshes, Watch sync, and strictly guarded `undoLastLog` (verifies exact field snapshot and invalidates on edits, deletions, or remote Watch sync).
- **Shared Theme Palette (`Hydro/Theme/HydroTheme.swift`)**:
  - Consolidated `Color.hydroCyan`, `Color.hydroBlue`, `Color.hydroTeal`, `Color.hydroSuccess`, `hydroRingColors(isGoalReached:)`, `Color(hydroHex:)`, and cross-platform background helpers across iOS, watchOS, WidgetKit, and macOS.
- **Log Editing, Undo UX & Unit Tests**:
  - Extended `CustomIntakeSheet.swift` for both adding and editing logs (showing read-only `Source` and `Last Updated` metadata in edit mode) and added tap-to-edit + Undo banner in `ContentView.swift`, `HistoryView.swift`, and `HydroWatch`.
  - Expanded `Hydro/Localizable.xcstrings` to 158 keys (`en` + `es`).
  - Added `HydroTests/HydrationServiceTests.swift` and `HydroTests/HydroMigrationTests.swift` (including real SQLite `V1 -> V2` migration verification), bringing the test suite to 48 passing tests across 10 suites.

### Changed & Fixed
- **WaterLog V2 Metadata (`Hydro/Models/WaterLog.swift`)**: Added defaulted/optional fields (`source`, `updatedAt`, `containerID`, `containerIconOverride`, `containerColorHex`) while preserving `id`, `timestamp`, `amountMl`, `containerType`, and `ContainerPreset` compatibility.
- **Technical Debt Fixes from `PROJECT_AUDIT.md`**:
  - Unified `HistoryView.deleteLog` through `HydrationService`, fixing missing `HydroWidgetStore` snapshot refreshes when deleting today's logs from History.
  - Aligned `CustomIntakeSheet` slider and delta adjustment ceiling to `3000 ml` (`HydrationCalculator.maxCustomSliderMl`).
  - Updated `SettingsView` to read app version and build number dynamically from `Bundle.main`.
  - Upgraded `WatchSyncManager` tombstones from unsorted `Set.suffix(500)` to timestamped `[UUID: Date]` (`hydro.watchsync.deletedTimestamps.v2`) with deterministic oldest-first pruning, fixed `WatchSyncMerger` when `currentGoalUpdatedAt == nil`, and added remote edit (`updatedAt`) merging + `didApplyRemoteChangesNotification`.
  - Scoped `ContentView` / `WatchLogsView` queries and unified `HydroTests` bundle identifier to `com.ferrandini.hydro.app.tests`.

---

## [1.2.0] - 2026-12-06

### Added
- **Apple Watch Companion & Standalone App (`HydroWatch/`, watchOS 10.0+)**:
  - `HydroWatchApp.swift`: `@main` watchOS entry point configuring SwiftData `.modelContainer(sharedModelContainer)` and `WatchMainView` with vertical-paged `TabView(.verticalPage)` navigation and scene-phase sync.
  - `Views/WatchContentView.swift`: Compact circular progress gauge displaying today's intake, daily goal, completion percentage, goal-reached badge, and quick-add buttons (`+250 ml`, `+500 ml`, `+750 ml`, plus custom entry).
  - `Views/WatchCustomIntakeView.swift`: Custom volume entry tailored for Apple Watch using Digital Crown rotation (`.digitalCrownRotation`), `+/- 50 ml` step buttons, and a 2-column `ContainerPreset` selector.
  - `Views/WatchLogsView.swift`: Today's hydration log list with localized container icons/names, timestamps, and swipe-to-delete (`.onDelete`) propagated to iPhone.
  - `Views/WatchSettingsView.swift`: Daily goal configuration (`500 ml – 5,000 ml`) via Digital Crown and quick presets (`1500`, `2000`, `2500`, `3000` ml), live iPhone companion sync indicators (`Status`, `Companion App`, `Last Sync`), and manual `Sync Now` trigger.
  - `HydroWatch/Info.plist` (`WKCompanionAppBundleIdentifier`) and `HydroWatch/Assets.xcassets` (`AppIcon`, `AccentColor`).
- **Two-Way iPhone ↔ Apple Watch Sync (`Hydro/Sync/`)**:
  - `WatchSyncPayload.swift`: Added `WatchWaterLogDTO`, `WatchSyncPayload` (ISO-8601 JSON serialization for `WCSession`), and pure `WatchSyncMerger` merge engine with `UUID` deduplication, deletion tombstone enforcement, and latest-write-wins `dailyGoalMl` timestamp resolution.
  - `WatchSyncManager.swift`: Added `@MainActor` `WCSessionDelegate` orchestrating `sendMessage`, `transferUserInfo`, `updateApplicationContext`, persisted deletion tombstones (`UserDefaults`), and iOS `HydroWidgetStore` timeline refresh on incoming Watch updates.
- **Watch & Sync Localization and Unit Tests**:
  - Expanded `Hydro/Localizable.xcstrings` to 113 keys with full English (`en`) and Spanish (`es`) translations for Watch views and sync status labels.
  - Added `HydroTests/WatchSyncPayloadTests.swift` covering payload serialization, `UUID` deduplication, tombstone deletion persistence, goal timestamp resolution, and Watch Spanish localization keys.
- **Configurable Hourly Hydration Reminders (`Hydro/ReminderScheduler.swift`, `SettingsView.swift`, `HydroApp.swift`)**:
  - Added `ReminderScheduler` using `UNUserNotificationCenter` to schedule repeating hourly calendar notifications (`:00` of every hour) across a configurable start/end hour window, defaulting to **08:00 – 22:00** (15 daily reminders).
  - Added a localized **Reminders** section in `SettingsView` with an **Hourly Reminders** toggle, 24-hour Start/End pickers, permission-denied recovery button linking to iOS Settings, and automatic sync on foreground activation.
  - Added `HydroTests/ReminderSchedulerTests.swift` covering default 08:00–22:00 scheduling, single-hour and overnight wrap-around ranges, clamping, formatting, and localized `UNNotificationRequest` generation.
- **Home Screen WidgetKit Extension (`HydroWidget/`)**:
  - Added `HydroWidget` extension target supporting `.systemSmall` and `.systemMedium` home screen widgets with a live filling vector water glass (`WaterGlassView.swift`), percentage, and daily volume breakdown without triggering system icon-change alerts.
  - Added `Hydro/WidgetShared/HydroWidgetData.swift` (`HydroWidgetSnapshot`, `HydroWidgetStore`) to sync today's intake and daily goal between `Hydro` and `HydroWidget` via App Group `UserDefaults` (`group.com.ferrandini.hydro.app`) with automatic midnight reset and fallback to standard defaults.
  - Added `HydroTests/HydroWidgetDataTests.swift` verifying progress calculation, 100% clamping, midnight reset, shared store round-trips, and fixed `AppIcon` asset structure.
  - Added localized widget strings (`Daily Hydration`, description, and volume ratio) to `Hydro/Localizable.xcstrings`.

### Changed
- **iOS Sync Integration**:
  - Wired `WatchSyncManager.shared` across `HydroApp.swift`, `ContentView.swift`, `CustomIntakeSheet.swift`, `HistoryView.swift`, and `SettingsView.swift` to broadcast log additions, single deletions, bulk clear-all actions, and daily goal updates.
- **Fixed 75% Water-Glass App Icon**:
  - Replaced dynamic alternate app icon switching (`AppIconManager`) with a permanent fixed 75% water-glass icon in `Hydro/Assets.xcassets/AppIcon.appiconset` to avoid intrusive iOS system confirmation alerts.
- **Xcode Project & Package Configuration**:
  - Updated `Hydro.xcodeproj/project.pbxproj` and created `Hydro.xcodeproj/xcshareddata/xcschemes/HydroWatch.xcscheme` (`SDKROOT = watchos`, `WATCHOS_DEPLOYMENT_TARGET = 10.0`, `TARGETED_DEVICE_FAMILY = 4`), embedding `HydroWatch.app` in `Hydro.app` and sharing `WaterLog.swift`, `Localization.swift`, `Localizable.xcstrings`, and `Hydro/Sync/` between targets.
  - Updated `Package.swift` target excludes (`Hydro.entitlements`) while keeping `HydroWatch/` outside the SPM library target so `swift test` runs cleanly on macOS.

---

## [1.1.0] - 2026-12-05

### Added
- **Spanish (`es`) Localization via String Catalog (`Hydro/Localizable.xcstrings`)**:
  - Added full Spanish translations and plural rules (`sourceLanguage: "en"`) for all user-facing strings across tabs, navigation titles, buttons, empty states, Swift Charts legends/axes, alerts, accessibility labels, and interpolated metrics.
- **Localization Infrastructure (`Hydro/Localization.swift`)**:
  - Added `HydroBundle.current` resolving `Bundle.module` under `SWIFT_PACKAGE` and `Bundle.main` in Xcode app targets.
  - Added `L10n` helper (`string(_:locale:)`, `dynamic(_:locale:)`, `localizedBundle(for:)`).
- **Localized Container Display (`Hydro/Models/WaterLog.swift`)**:
  - Added `WaterLog.localizedContainerName` / `localizedContainerName(locale:)` and `ContainerPreset.localizedName` / `localizedName(locale:)`.
- **Localization Test Suite (`HydroTests/LocalizationTests.swift`)**:
  - Added tests verifying English and Spanish `.lproj` bundle resolution, `ContainerPreset` and `WaterLog` translations, core UI strings, interpolated/pluralized Spanish formatting, and `Localizable.xcstrings` key completeness.

### Changed
- **Localized UI Views & Components**:
  - Updated `HydroApp.swift`, `ContentView.swift`, `HistoryView.swift`, `SettingsView.swift`, `ProgressRingView.swift`, `QuickAddButton.swift`, and `CustomIntakeSheet.swift` to use `L10n` while preserving stable English `WaterLog.containerType` and `ContainerPreset.rawValue` persistence keys.
- **Build & Project Configuration**:
  - Updated `Package.swift` with `defaultLocalization: "en"` and `.process("Localizable.xcstrings")`.
  - Updated `Hydro.xcodeproj/project.pbxproj` to include `"es"` in `knownRegions` along with `Localization.swift`, `Localizable.xcstrings`, and `LocalizationTests.swift`.

---

## [1.0.0] - 2026-11-27

### Added
- **Core Architecture & App Entry (`HydroApp.swift`)**:
  - Implemented `@main` struct with `.modelContainer(for: WaterLog.self)`.
  - Structured tab navigation linking Dashboard, History, and Settings.
- **Data Persistence & SwiftData Model (`WaterLog.swift`)**:
  - Defined `@Model` class `WaterLog` with `id: UUID`, `timestamp: Date`, `amountMl: Double`, and `containerType: String`.
  - Initialized schema with default container types (`Glass`, `Bottle`, `Flask`, `Custom`).
- **Dashboard View (`ContentView.swift`)**:
  - Animated `ProgressRingView` rendering circular intake completion with dynamic percentage indicator.
  - One-tap quick intake buttons for `+250ml`, `+500ml`, and `+750ml`.
  - Celebration badge banner triggered upon reaching 100% of daily hydration target.
  - Today's chronological log list with swipe-to-delete support (`.onDelete`).
- **History View (`HistoryView.swift`)**:
  - 7-day hydration bar graph powered by Swift Charts (`BarMark`).
  - Target threshold visual line indicator using `RuleMark`.
  - Historical grouping of past days with day-by-day totals and breakdown.
- **Settings View (`SettingsView.swift`)**:
  - Daily hydration goal adjustment via interactive `Stepper` and continuous `Slider`.
  - Persistent preference storage via `@AppStorage("dailyGoalMl")`.
  - "Clear All Data" action with confirmation alert (`role: .destructive`).
- **Reusable UI Components**:
  - `ProgressRingView`: Animated circular arc with smooth spring response and color gradients.
  - `QuickAddButton`: Ergonomic capsule button with sensory haptic feedback.
  - `CustomIntakeSheet`: Interactive modal sheet for custom volume logging and container selection.
- **Assets & Styling**:
  - Configured `Assets.xcassets` with AppIcon and dynamic color set (`AccentColor`, `HydroBlue`, `HydroCyan`).
- **Project & Build Configurations**:
  - Configured `Hydro.xcodeproj` with `project.pbxproj` targeting iOS 17.0+.
  - Added unit test suite in `HydroTests/` covering SwiftData operations, goal calculations, and date aggregation.
- **Documentation**:
  - Comprehensive technical architecture documentation in `docs/ARCHITECTURE.md`.
  - Quick-start guide and build instructions in `README.md`.
