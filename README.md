# Hydro 💧

> **Hydro** is an elegant, privacy-first hydration tracking app for **iOS 17+** and **watchOS 10+** built natively with **SwiftUI**, **SwiftData**, **Swift Charts**, **WidgetKit**, and **WatchConnectivity**.

[![Platform](https://img.shields.io/badge/Platform-iOS%2017.0%2B%20%7C%20watchOS%2010.0%2B-blue.svg)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)](https://swift.org)
[![Xcode](https://img.shields.io/badge/Xcode-15.0%2B-blue.svg)](https://developer.apple.com/xcode/)
[![Architecture](https://img.shields.io/badge/Architecture-SwiftUI%20%2B%20SwiftData-brightgreen.svg)](docs/ARCHITECTURE.md)

---

## ✨ Features

- 🎯 **Daily Progress Dashboard**
  - Interactive circular progress ring showing current intake against the daily goal.
  - Percentage and remaining intake indicators with animated transitions.
  - Celebration badge when meeting or exceeding the target.

- ⚡ **One-Tap Quick Logging, Editing & Safe Undo**
  - Dynamic quick-add buttons backed by customizable `CustomContainer` presets (seeded with `+250 ml` Glass, `+500 ml` Bottle, `+750 ml` Flask, `+350 ml` Mug) plus a `+` custom intake sheet.
  - Tap any log entry on iPhone or Apple Watch to edit volume, timestamp, or container, and inspect entry `source` metadata.
  - Non-intrusive Undo banner to revert the last added entry, strictly guarded against reverting modified or remotely synced records.
  - Sensory haptic feedback on every intake event.

- 📊 **History (`7D / 30D / 12M`), Monthly Calendar & Local Intelligence**
  - Interactive `7D / 30D / 12M` Swift Charts evolution graphs (`StatisticsEngine`) with a daily goal `RuleMark` and clear distinction between **No data**, **Below goal**, and **Goal met** days.
  - Interactive **Monthly Calendar** (`HistoryCalendarCard`) with non-color status badges and tap-to-inspect day totals, plus **24-Hour Distribution** (`HourlyDistributionCard`) highlighting learned peak hydration hours.
  - Active-day compliance rate, current/best streaks, 7-day / 30-day / 12-month period comparisons.
  - On-device **Local Intelligence Engine** (`HydrationInsightCard` powered by `HydrationPaceEngine`, `HabitLearningEngine`, and `GoalPredictionEngine`): shows real-time hydration pace (`Ahead`, `On Track`, `Slightly Behind`, `Behind`), expected intake vs. delta, time since last intake, and calm goal completion estimates only when statistical confidence is sufficient.
  - **Opt-In Adaptive Daily Goal (`AdaptiveGoalEngine`, `AdaptiveGoalCoordinator`, `AdaptiveGoalSettingsView`)**: optionally suggests or auto-applies `50 ml`-rounded daily goal supplements from HealthKit `HKWorkout` duration/active energy (~`400 ml/h`, up to `1.25x`) and `WeatherKit` ambient heat/humidity (`+200` to `+600 ml`, plus `+100 ml` high-humidity bonus), strictly capped at `+1,000 ml/day` (`5,000 ml` max total), zero prompts on launch, and automatically resetting to the base `dailyGoalMl` at midnight `00:00`.

- ⚙️ **Customizable Settings, Containers & Smart Adaptive Reminders**
  - Stepper and slider to personalize daily hydration targets (500 ml – 5,000 ml).
  - Manage Containers screen (`ContainersManagementView`) to create, edit, toggle, reorder, and delete custom containers.
  - **Smart & Manual Adaptive Reminders** (`ReminderEngine` + `ReminderNotificationManager` + `ReminderSettingsView`): respects active hours (daytime or overnight), active weekdays, minimum intervals, daily caps, learned morning start time, snooze/pause overrides, automatic goal-met cancellation, `.ahead` suppression in Smart mode, interactive notification actions (`+250 ml`, `Snooze`, `Pause today`), and iOS `BGAppRefreshTask` re-evaluation.
  - Data reset with confirmation alert to purge all logged entries.

- 🔒 **Privacy-First Storage, Portable Backups & Opt-In iCloud (`CloudKit`)**
  - Powered by Apple's native **SwiftData** framework with 100% local-first default storage and zero analytics.
  - **CSV & JSON Export + Safe JSON Restore (`DataExportService`, `DataBackupView`)**: Export filtered history (`All History`, `Last 30 Days`, `Last 12 Months`) as RFC 4180 CSV (with formula-injection protection) or versioned JSON (`HydroBackupDocument`) via `.fileExporter` / `ShareLink`, and restore JSON backups with duplicate-free `UUID`/`presetKey` merge.
  - **Opt-In iCloud Sync (`CloudKitSyncService`)**: Private `iCloud.com.ferrandini.hydro.app` database sync (disabled by default) with automatic fallback to local `Hydro.store` storage if iCloud is unavailable.

- 🌍 **English & Spanish (`es`) Localization & Dual Volume Units (`ml` / `L` / `fl oz`)**
  - Full bilingual support via Xcode String Catalog (`Hydro/Localizable.xcstrings`) with `en` source and complete `es` translations, plural rules, and VoiceOver accessibility labels.
  - **Dual Units (`HydrationVolumeFormatter`)**: Supports `Auto (System)` (resolving US locales to `fl oz` and metric locales to `ml`/`L`) or manual overrides (`Metric (ml / L)`, `Milliliters (ml)`, `Fluid Ounces (fl oz)`) synced across iPhone, Apple Watch, Widgets, and Siri (`VolumeInputUnitAppEnum`), while keeping all SwiftData, `WatchSyncPayload`, `HealthKit`, and backup records canonically in `ml`.
  - Locale-independent SwiftData persistence: `WaterLog.containerType` remains stored as stable English keys (`Glass`, `Bottle`, `Flask`, etc.) and maps to localized display names (`Vaso`, `Botella`, `Termo`, etc.) at render time.

- 🥛 **Interactive Home, Lock Screen & StandBy Widgets (`WidgetKit`) + Siri Shortcuts (`AppIntents`)**
  - `HydroWidget` extension supporting `.systemSmall`, `.systemMedium` (with last log), `.systemLarge` (pace status, recent logs, and interactive `+250 ml` / `+500 ml` / `+750 ml` buttons), Lock Screen (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`), and **iOS 17+ StandBy / Night Mode** (`widgetRenderingMode`, `showsWidgetContainerBackground`, `.widgetAccentable()`) backed by shared App Group SwiftData storage (`group.com.ferrandini.hydro.app`).
  - **Siri & Shortcuts (`HydroShortcutsProvider`)**: 5 localized English & Spanish voice shortcuts (`Log250MlIntent`, `Log500MlIntent`, `Log750MlIntent`, `LogCustomWaterIntent`, `GetHydrationProgressIntent`, `GetRemainingWaterIntent`) executed through `HydrationService`.
  - Fixed 75% water-glass `AppIcon` bundled in `Assets.xcassets`.

- ⌚ **Apple Watch App (`HydroWatch`), Complications & Smart Stack (`HydroWatchWidget`), Offline Queue & HealthKit (`dietaryWater`)**
  - Native watchOS 10+ app using vertical-paged navigation (`TabView(.verticalPage)`) with a compact progress gauge, remaining ml badge, guaranteed `+250 ml` & `+500 ml` quick-add buttons, Digital Crown custom intake (`WatchCustomIntakeView`), today's log list (`WatchLogsView`), and Watch settings (`WatchSettingsView`) showing live `Pending Queue` status.
  - **`HydroWatchWidget` (watchOS 10+ WidgetKit Extension)**: Watch Face complications (`.accessoryCircular`, `.accessoryCorner`, `.accessoryInline`) and interactive Smart Stack card (`.accessoryRectangular`) with one-tap `+250 ml` logging (`LogWatch250MlIntent` / `WatchWidgetExecutor`), automatic midnight `00:00` reset, shared Watch App Group `Hydro.store` (`group.com.ferrandini.hydro.app`) with non-destructive Watch `default.store` migration, and `WatchSyncPendingStore` queuing for duplicate-free iPhone sync.
  - Real-time and offline-resilient two-way iPhone ↔ Apple Watch synchronization via `WatchConnectivity` (`WatchSyncManager`, `PendingSyncOperation` queue with per-UUID coalescing, `WatchSyncMerger` timestamp conflict resolution, and `[UUID: Date]` deletion tombstones).
  - **Opt-In Apple Health (`HealthKitService`)**: Privacy-first `dietaryWater` sync (`isHealthKitEnabled = false` by default, zero unsolicited prompts) using `HKMetadataKeySyncIdentifier` & `HealthKitSyncLedger` to sync Hydro logs without duplicates and import external water samples (`IntakeSource.healthKitExternal`) without sync loops.

---

## 🏗 Architecture & Codebase Structure

Hydro is built using the native SwiftUI + SwiftData Model-View (MV) pattern. Complete architectural specifications, schema designs, and design decisions are documented in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```
Hydro/
├── HydroApp.swift                 # iOS entry point with HydroModelContainerFactory & HydrationService
├── Hydro.entitlements             # App Group, HealthKit, WeatherKit & iCloud CloudKit entitlements
├── Localization.swift             # HydroBundle & L10n localization lookup helper
├── ReminderScheduler.swift        # Configurable hourly local notifications (08:00–22:00 default)
├── Localizable.xcstrings          # String Catalog (521 entries: en source + es translations)
├── en.lproj/
│   ├── AppShortcuts.strings       # English Siri App Shortcut phrases
│   └── InfoPlist.strings          # English HealthKit usage descriptions
├── es.lproj/
│   ├── AppShortcuts.strings       # Spanish Siri App Shortcut phrases
│   └── InfoPlist.strings          # Spanish HealthKit usage descriptions
├── HealthKit/
│   └── HealthKitService.swift     # Opt-in dietaryWater sync, ledger & loop-free import/export
├── Intents/
│   ├── HydroAppIntents.swift      # HydroIntentExecutor & AppIntents (iOS Widget + Siri)
│   ├── HydroWatchIntents.swift    # WatchWidgetExecutor & LogWatch250MlIntent (Smart Stack)
│   └── HydroShortcutsProvider.swift # 5 bilingual AppShortcuts for Siri & Shortcuts
├── Models/
│   ├── HydroSchema.swift          # HydroSchemaV1 -> V2, HydroMigrationPlan & container factory
│   ├── WaterLog.swift             # @Model entity, IntakeSource & ContainerPreset compatibility
│   └── CustomContainer.swift      # @Model custom container presets & default seeding
├── Intelligence/
│   ├── HydrationLogSample.swift   # Value-type log bridge & IntelligenceConfidence enum
│   ├── HydrationPaceEngine.swift  # Expected active-window pace (daytime & overnight shifts)
│   ├── HabitLearningEngine.swift  # Statistical habit profile, DaySlots, EMA & confidence score
│   ├── GoalPredictionEngine.swift # Calm goal completion forecast with strict insufficiency guards
│   ├── StatisticsEngine.swift     # Active-day compliance, streaks, 7d/30d deltas & day statuses
│   ├── AdaptiveGoalEngine.swift   # Pure Workout (HKWorkout) & Weather heat/humidity supplement engine
│   ├── WeatherContextService.swift# Opt-in WeatherKit + CoreLocation client abstraction
│   └── AdaptiveGoalCoordinator.swift # Weather cache, midnight reset & shared effectiveDailyGoalMl sync
├── Reminders/
│   ├── ReminderConfiguration.swift# ReminderMode (.smart/.manual), config & dispatch store
│   ├── ReminderEngine.swift       # Pure deterministic adaptive notification planner
│   └── ReminderNotificationManager.swift # UNUserNotificationCenter actions & lifecycle coordinator
├── Services/
│   ├── HydrationCalculator.swift  # Shared pure domain calculations, IntakeSource & validation
│   ├── HydrationService.swift     # Central @MainActor CRUD, safe undo, containers & widget/Watch sync
│   ├── HydrationVolumeFormatter.swift # Metric (ml/L) <-> US fl oz formatter, bounds & presets
│   └── DataExportService.swift    # RFC 4180 CSV export, versioned JSON backup & safe merge import
├── Theme/
│   └── HydroTheme.swift           # Shared brand colors, hex parser & cross-platform backgrounds
├── Sync/
│   ├── WatchSyncPayload.swift     # Codable DTOs, payload & WatchSyncMerger deduplication/edits
│   ├── WatchSyncManager.swift     # WCSessionDelegate two-way sync & timestamped tombstones
│   └── CloudKitSyncService.swift  # Opt-in private CloudKit status & remote-change coordinator
├── WidgetShared/
│   └── HydroWidgetData.swift      # Shared App Group snapshot store for WidgetKit
├── Views/
│   ├── ContentView.swift          # iOS main dashboard, dynamic quick-add, undo & today's logs
│   ├── HistoryView.swift          # 7-day Swift Charts bar graph & editable past logs
│   ├── SettingsView.swift         # 8-section HIG Settings (Goal, Schedules, Watch/Health/iCloud/Siri)
│   ├── HealthKitSettingsView.swift# Opt-in Apple Health permissions, external stats & privacy
│   ├── AdaptiveGoalSettingsView.swift # Opt-in Workout & Weather adaptive target configuration
│   ├── DataBackupView.swift       # Opt-in iCloud Sync, CSV/JSON export & JSON backup restore
│   ├── ReminderSettingsView.swift # Smart/manual mode, weekdays, limits & snooze/pause controls
│   └── ContainersManagementView.swift # Create, edit, toggle, reorder & delete custom containers
├── Components/
│   ├── ProgressRingView.swift     # Animated circular intake progress ring (Dynamic Type ready)
│   ├── QuickAddButton.swift       # Reusable quick-add capsule button (>= 44pt target)
│   ├── HydrationInsightCard.swift # Compact local pace, last intake & conditional ETA card
│   ├── HistoryCalendarCard.swift  # Monthly calendar grid with status markers & day detail pill
│   ├── HourlyDistributionCard.swift # 24-hour Swift Charts bar graph highlighting peak hours
│   └── CustomIntakeSheet.swift    # Unified add/edit modal sheet for water intake logs
└── Assets.xcassets/               # Fixed 75% AppIcon and semantic accent colors
HydroWatch/
├── HydroWatchApp.swift            # watchOS 10+ entry point & vertical-paged WatchMainView
├── HydroWatch.entitlements        # App Group entitlement for Watch & HydroWatchWidget sharing
├── Info.plist                     # Companion app identifier & watchOS configuration
├── Views/
│   ├── WatchContentView.swift     # Compact progress gauge, active quick-add & undo controls
│   ├── WatchCustomIntakeView.swift# Digital Crown add/edit view & container grid
│   ├── WatchLogsView.swift        # Today's log list with tap-to-edit & confirmed delete
│   └── WatchSettingsView.swift    # Digital Crown daily goal & companion sync status
└── Assets.xcassets/               # Watch AppIcon & AccentColor
HydroWatchWidget/                  # watchOS 10+ WidgetKit extension (Complications & Smart Stack)
├── HydroWatchWidget.swift         # Shared-store TimelineProvider & WidgetBundle entry point
├── HydroWatchWidgetView.swift     # Circular, Corner, Inline & interactive Smart Stack layouts
├── HydroWatchWidget.entitlements  # App Group entitlement matching HydroWatch
└── Info.plist                     # WidgetKit extension configuration
HydroWidget/                       # Interactive WidgetKit extension (Home & Lock Screen)
├── HydroWidget.swift              # Shared-store TimelineProvider & WidgetBundle entry point
├── HydroWidgetView.swift          # Small, Medium, Large (interactive) & Lock Screen layouts
└── WaterGlassView.swift           # Vector filling water glass graphic
HydroTests/                        # Unit test suite (123 tests across 21 suites)
Hydro.xcodeproj/                   # Xcode project (Hydro, HydroWatch, HydroWidget, HydroWatchWidget, HydroTests)
Package.swift                      # Swift Package manifest (defaultLocalization: "en")
docs/
├── ARCHITECTURE.md                # System architecture, sync & UX documentation
└── BACKLOG.md                     # Prioritized post-2.0 product & engineering backlog (Spanish)
PROJECT_AUDIT.md                   # Hydro 2.0 Phase 0 technical audit (Spanish)
PROJECT_STATUS.md                  # Hydro 2.0 phase & milestone tracker (Spanish)
HYDRO_2_FINAL_REPORT.md            # Hydro 2.0 Phase 7 final QA & architecture report (Spanish)
README.md                          # Project documentation and quick start
CHANGELOG.md                       # Version changelog
```

---

## 📋 Data Model

The core persistence entities are `WaterLog` (`Hydro/Models/WaterLog.swift`) and `CustomContainer` (`Hydro/Models/CustomContainer.swift`), managed under `HydroSchemaV1` → `HydroSchemaV2` and `HydroMigrationPlan` (`Hydro/Models/HydroSchema.swift`):

```swift
@Model
final class WaterLog: Identifiable {
    var id: UUID
    var timestamp: Date
    var amountMl: Double
    var containerType: String
    var source: String = "ios_app"
    var updatedAt: Date?
    var containerID: UUID?
    var containerIconOverride: String?
    var containerColorHex: String?
}
```

---

## 🌍 Localization (`en` / `es`)

Hydro uses an Xcode 15+ String Catalog at `Hydro/Localizable.xcstrings` (`sourceLanguage: "en"`) with full Spanish (`es`) translations and pluralization rules:

- **Cross-target resource resolution (`Hydro/Localization.swift`)**: `HydroBundle.current` resolves `Bundle.module` under Swift Package Manager (`#if SWIFT_PACKAGE`) and `Bundle.main` in the Xcode app target, allowing `L10n.string(_:locale:)` and `L10n.dynamic(_:locale:)` to work identically in app builds and `swift test`.
- **Language-safe persistence (`Hydro/Models/WaterLog.swift`)**: `WaterLog.containerType` and `ContainerPreset.rawValue` stay in English for storage and SF Symbol icon matching (`containerIcon`), while `localizedContainerName` and `ContainerPreset.localizedName` render the active locale's display name.

---

## ⌚ Apple Watch & Two-Way Sync (`WatchConnectivity`)

`HydroWatch` targets **watchOS 10.0+** and shares `WaterLog.swift`, `Localization.swift`, `Localizable.xcstrings`, and `Hydro/Sync/` with the iOS `Hydro` target:

- **Hybrid `WCSession` Transport & Offline Queue (`WatchSyncManager`)**: Uses `sendMessage` when reachable, falls back to `transferUserInfo` + `updateApplicationContext`, and persists a coalesced `PendingSyncOperation` queue (`hydro.watchsync.pendingOps.v1`) while offline, flushing automatically on reconnection.
- **Deterministic Log & Container Merge (`WatchSyncMerger`)**: Deduplicates `WaterLog` entries by `UUID`, resolves simultaneous Watch/iPhone edits by newer `updatedAt`, enforces timestamped deletion tombstones (`[UUID: Date]`), resolves `dailyGoalMl` conflicts using latest-write-wins timestamps (`dailyGoalUpdatedAt`), and authoritatively syncs the iPhone `CustomContainer` catalog (`WatchCustomContainerDTO`, `PendingSyncOperation.containerCatalog`) to `HydroWatch` (`WatchContentView`, `WatchSettingsView` `Active Containers`) with `UUID`/`presetKey` deduplication while preserving historical `WaterLog` records.
- **Widget Synchronization**: When the iOS app merges new Watch logs or goal changes, `WatchSyncManager` refreshes `HydroWidgetStore` and reloads WidgetKit timelines.

---

## 🚀 Getting Started

### Prerequisites
- macOS Sonoma 14.0 or later
- Xcode 15.0 or later (with iOS 17 SDK)
- Command Line Tools for Xcode installed (`xcode-select --install`)

### Opening in Xcode
1. Clone or open the repository folder.
2. Double-click `Hydro.xcodeproj` or open via Terminal:
   ```bash
   open Hydro.xcodeproj
   ```
3. Select an iOS 17+ Simulator (e.g., **iPhone 16** or **iPhone 15 Pro**).
4. Press `Cmd + R` to build and run.

### Building via Command Line (`xcodebuild`)
To compile the iOS or Apple Watch target using `xcodebuild`:

```bash
# Build iOS app (embeds HydroWatch & HydroWidget)
xcodebuild \
  -project Hydro.xcodeproj \
  -scheme Hydro \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  build

# Build watchOS app directly
xcodebuild \
  -project Hydro.xcodeproj \
  -scheme HydroWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 10 (46mm)' \
  build
```

---

## 🧪 Testing

Hydro includes a comprehensive test suite in `HydroTests/` (123 tests across 21 suites) verifying:
- `WaterLog` model creation, formatting, and localized container names
- `HydrationService` validation (`> 0`, `<= 5000 ml`, finite, duplicate UUID prevention), editing, safe single-entry undo, and `CustomContainer` CRUD/seeding/reordering (`HydrationServiceTests`)
- Dual volume units (`UnitSupportTests`: `Auto (System)` resolution, exact `ml ↔ fl oz` round-trips, invariant canonical `ml` storage, natural `fl oz` bounds/presets, `WatchSyncPayload` unit sync, Siri `LogCustomWaterIntent` `fl oz` logging, Spanish unit strings)
- Non-destructive SQLite migration from `HydroSchemaV1` to `HydroSchemaV2`, automatic startup incorporation of legacy App Group & sandbox `default.store` databases into an existing `Hydro.store` (including temp-copy `PRAGMA wal_checkpoint(TRUNCATE);` WAL replay, `SQLite3` fallback, and `.v1backup` recovery), and per-key `UserDefaults` migration (`HydroMigrationTests`, `WidgetAndIntentsTests`)
- CSV RFC 4180 export with formula-injection protection, `ExportTimeRange` filtering, versioned JSON backup round-trip & duplicate-free merge import, CloudKit schema defaults compatibility + local `Hydro.store` fallback, `CloudKitSyncService` opt-in state, and Spanish P4 strings (`DataExportAndCloudKitTests`)
- Opt-in adaptive daily goal adjustments from `HKWorkout` & `WeatherKit` heat/humidity (`AdaptiveGoalEngineTests`: 50 ml rounding, `+1,000 ml` / `5,000 ml` caps, midnight & DST reset, Apply/Dismiss/Auto-Apply, zero-prompt & offline fallbacks, Spanish localization)
- Authoritative `iPhone → Apple Watch` `CustomContainer` catalog sync (`WatchCustomContainerDTO`, `PendingSyncOperation.containerCatalog`, `WatchSyncMerger.mergeContainers` `presetKey` deduplication & stale-timestamp guards, and end-to-end `HydrationService` → `WatchSyncManager` sync in `ContainerSyncTests`)
- Watch complications & interactive Smart Stack `+250 ml` execution (`WatchWidgetExecutor`), `WatchSyncPendingStore` queuing without duplicates, midnight reset, Watch App Group store migration, and Spanish Watch complication strings (`WatchWidgetAndComplicationsTests`)
- Motion-reactive `WaterMotionPhysics` gravity tilt, sloshing wave excitation/decay, and micro-tremor filtering (`WaterMotionPhysicsTests`)
- DST `23h`/`25h` wall-clock transitions, `23:59 → 00:01` midnight rollover, and full disk SQLite + `UserDefaults` persistence across simulated restarts (`Phase7EdgeCaseTests`)
- Interactive Widget quick-adds, enriched `HydroWidgetSnapshot`, Siri `AppIntents`, and Spanish `AppShortcuts.strings` (`WidgetAndIntentsTests`)
- Opt-in Apple HealthKit `dietaryWater` authorization states, loop-free export/import (`HealthKitSyncLedger`), and Watch offline `PendingSyncOperation` queue coalescing, flushing, and timestamp conflict resolution (`HealthKitAndWatchSyncTests`)
- Local intelligence engines (`IntelligenceEnginesTests`): `HydrationPaceEngine` (daytime/overnight windows, timezones, modified goals), `HabitLearningEngine` (irregular logs, insufficient-data guards), `GoalPredictionEngine` (no-guess guards, active-window bounds), and `StatisticsEngine` (`noData` vs `belowGoal`, streaks, 7d/30d/12m comparisons, `calendarMonthGrid`)
- Adaptive reminder planning (`ReminderEngineTests` with `MockNotificationCenterClient`) & legacy hourly scheduling (`ReminderSchedulerTests`)
- Daily intake summation, weekly aggregation, and boundary conditions
- SwiftData insertion and deletion operations
- Two-way Watch sync payload encoding/decoding, UUID deduplication, timestamped deletion tombstones, edit merging, and goal resolution (`WatchSyncPayloadTests`)
- Widget snapshot formatting (`HydroWidgetDataTests`)
- Spanish (`es`) String Catalog completeness (521 entries), plurals, and `.lproj` bundle lookup (`LocalizationTests`)

To run the unit tests via Swift Package Manager or `xcodebuild`:

```bash
swift test
```

```bash
xcodebuild \
  -project Hydro.xcodeproj \
  -scheme HydroTests \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  test
```

---

## 📄 License

This project is licensed under the MIT License.
