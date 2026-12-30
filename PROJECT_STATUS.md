# Estado del Proyecto — Hydro 2.0

**Última actualización:** 2026-12-30  
**Versión actual en código:** 1.7.1 (Build 9) — Fases 0–7 + Backlog P1–P5 completados y verificados  
**Fase activa:** Fase 7 — Auditoría Final y QA (Completada; pendiente únicamente validación manual en dispositivo físico)  
**Documento de referencia:** [PROJECT_AUDIT.md](file:///Users/aferrandini/Downloads/Test/PROJECT_AUDIT.md) · [HYDRO_2_FINAL_REPORT.md](file:///Users/aferrandini/Downloads/Test/HYDRO_2_FINAL_REPORT.md)

---

## 1. Resumen Ejecutivo de Estado

| Componente / Target | Estado Actual | Notas |
| :--- | :---: | :--- |
| `Hydro` (iOS 17.0+) | 🟢 Operativo (`xcodebuild` OK) | `HydrationService`, inteligencia local, meta adaptativa opt-in (`HKWorkout` + `WeatherKit`), recordatorios adaptativos, Siri, HealthKit opt-in, iCloud `CloudKit` opt-in + Export/Import CSV/JSON, unidades duales (`ml`/`L`/`fl oz`), App Group `.store` |
| `HydroWatch` (watchOS 10.0+) | 🟢 Operativo (`xcodebuild` OK) | App Group `Hydro.store`, `WatchSyncManager` compartido, catálogo `CustomContainer` + `preferredVolumeUnit` sincronizados, cola offline (`pendingOperationsCount`), embebe `HydroWatchWidget` |
| `HydroWidget` (WidgetKit iOS) | 🟢 Operativo (`xcodebuild` OK) | `.systemSmall`, `.systemMedium` (`lastLog`), `.systemLarge` (botones interactivos `+250/+500/+750`), Lock Screen, unidades duales y StandBy / Night Mode (`widgetRenderingMode`) |
| `HydroWatchWidget` (WidgetKit watchOS) | 🟢 Operativo (`xcodebuild` OK) | Complicaciones `.accessoryCircular`, `.accessoryCorner`, `.accessoryInline` + Smart Stack `.accessoryRectangular` interactivo (`+250 ml` vía `LogWatch250MlIntent`) y unidades duales |
| Localización (`en` / `es`) | 🟢 Operativo (`xcstringstool` OK) | 521 claves en `Localizable.xcstrings` + `AppShortcuts.strings` + `InfoPlist.strings` (`en` / `es`) |
| `HydroTests` (Swift Testing) | 🟢 123/123 pasando | 21 suites en `swift test` + `xcodebuild build-for-testing` limpio (incluye `UnitSupportTests`, `DataExportAndCloudKitTests`, `AdaptiveGoalEngineTests`, `ContainerSyncTests`, `WatchWidgetAndComplicationsTests`, `WaterMotionPhysicsTests`, migración legacy App Group/Sandbox/WAL, DST y reinicio en disco) |
| Auditoría Técnica & QA Final | 🟢 Completada | Documentada en `PROJECT_AUDIT.md` y `HYDRO_2_FINAL_REPORT.md` |

---

## 2. Roadmap y Checklist por Fases

### Fase 0: Auditoría Técnica *(Actual)*
- [x] Inventario completo de archivos, targets, esquemas, `Info.plist` y `entitlements`
- [x] Revisión de arquitectura actual (SwiftUI + SwiftData MV) y flujo entre iOS / Widget / Watch
- [x] Análisis de modelo SwiftData (`WaterLog`), `@AppStorage` y almacenamiento App Group
- [x] Identificación de duplicaciones, bugs latentes y riesgos de migración
- [x] Definición de arquitectura objetivo y plan priorizado para Hydro 2.0
- [x] Entrega de `PROJECT_AUDIT.md` y `PROJECT_STATUS.md`
- [x] Validación por `@verifier` de exactitud de rutas, símbolos e integridad sin modificaciones de código

### Fase 1: Consolidación del Núcleo y Deuda Técnica *(Completada y verificada)*
- [x] Extraer lógica compartida (`HydrationCalculator`, `HydroTheme`, `HydrationService`) eliminando duplicaciones entre iOS, Watch y Widget
- [x] Introducir `VersionedSchema` (`HydroSchemaV1` → `HydroSchemaV2`, `HydroMigrationPlan`) y eliminar `try! ModelContainer(...)` mediante `HydroModelContainerFactory` en `HydroApp` y `HydroWatchApp`
- [x] Planificar y ejecutar migración física del almacén `.store` hacia App Group (`group.com.ferrandini.hydro.app`) *(completada en Fase 5 mediante `HydroModelContainerFactory.sharedStoreURL()` y `migrateLegacyStoreIfNeeded`)*
- [x] Corregir recarga de widget faltante en `HistoryView.deleteLog` (unificado vía `HydrationService.deleteLog`)
- [x] Corregir límite inconsistente de `Slider` (2000 ml) vs delta (3000 ml) en `CustomIntakeSheet` (alineado a `50...3000 ml` y `HydrationCalculator.maxCustomSliderMl`)
- [x] Lectura dinámica de versión en `SettingsView` (`CFBundleShortVersionString` / `CFBundleVersion`)
- [x] Sustituir poda aleatoria de tombstones (`Set.suffix(500)`) en `WatchSyncManager` por diccionario `[UUID: Date]` (`hydro.watchsync.deletedTimestamps.v2`) y corregir check `currentGoalUpdatedAt == nil` en `WatchSyncMerger` + soporte de sincronización de ediciones (`updatedAt`)
- [x] Acotar consultas `@Query` en `ContentView` (`startOfDay`) y `WatchLogsView`, y unificar `PRODUCT_BUNDLE_IDENTIFIER` de `HydroTests` (`com.ferrandini.hydro.app.tests`)
- [x] Añadir `CustomContainer` (seeding idempotente de Glass/Bottle/Flask/Mug, CRUD y reordenamiento en `ContainersManagementView`), edición de registros (`CustomIntakeSheet`) y Undo seguro con guardián de integridad (`HydrationService.undoLastLog`)
- [x] Añadir pruebas unitarias de servicio y migración real SQLite V1 → V2 (`HydrationServiceTests` y `HydroMigrationTests`, 48/48 tests)

### Fase 2: Motor de Inteligencia Local *(Completada y verificada)*
- [x] Puente de valores puros `HydrationLogSample` e `IntelligenceConfidence` (`Hydro/Intelligence/HydrationLogSample.swift`) sin acoplamiento a `ModelContext`
- [x] `HydrationPaceEngine`: ritmo esperado lineal en ventanas diurnas (`08:00...22:00`) y nocturnas (`22:00...06:00`), soporte `calendar.timeZone`, `PaceThresholds` (`+10%`, `-10%`, `-25%`, base mínima `150 ml`) y 4 estados (`ahead`, `onTrack`, `slightlyBehind`, `behind`)
- [x] `HabitLearningEngine`: análisis estadístico local (`minActiveDays = 5`, `minTotalLogs = 10`, `lookbackDays = 60`, `emaAlpha = 0.30`), hora típica de inicio, franjas (`DaySlot`), promedios 24h, horas pico, intervalos, fin de semana vs semana y puntuación de confianza (`0.0...1.0`)
- [x] `GoalPredictionEngine`: predicción calmada de cumplimiento dentro de la ventana activa combinando ritmo de hoy + perfil histórico, con negativa estricta (`.insufficientData`) ante datos escasos y sin presionar consumo rápido
- [x] `StatisticsEngine`: métricas centralizadas para `HistoryView` distinguiendo `.noData`, `.belowGoal` y `.goalMet`, cumplimiento porcentual sobre días activos, racha actual y mejor racha, comparativas 7d/30d y distribución 24h
- [x] Integración UI en `ContentView` (`HydrationInsightCard`, `@Query` a 60 días, `@AppStorage` de ventana activa) y refactor de `HistoryView` + 198 claves `en`/`es` en `Localizable.xcstrings`
- [x] Suite de pruebas `HydroTests/IntelligenceEnginesTests.swift` (9 tests cubriendo logs irregulares, días sin datos, metas modificadas, turnos nocturnos, zonas horarias, datos insuficientes y metas ya alcanzadas)

### Fase 3: Recordatorios Inteligentes *(Completada y verificada)*
- [x] Preservar API legada de `Hydro/ReminderScheduler.swift` y los 5 tests existentes de `ReminderSchedulerTests`
- [x] `ReminderConfiguration` (`ReminderMode` `.smart`/`.manual`, horas inicio/fin, días activos `1...7`, `minimumIntervalMinutes` `30...180`, `maxDailyNotifications` `1...12`, `snoozeDurationMinutes` `15...120`, `snoozedUntil`, `pausedUntil`) y `ReminderPreferencesStore`
- [x] `ReminderEngine`: motor puro determinista evaluando tiempo desde última ingesta, meta diaria, `HydrationPaceEngine`, `HabitLearningEngine` (`typicalFirstIntakeMinutesFromMidnight`), ventanas diurnas/nocturnas, días activos, historial de envíos, supresión si `.ahead` en modo `.smart` o meta alcanzada, y permisos `.denied`/`.notDetermined`
- [x] `ReminderNotificationManager` + protocolo `NotificationCenterClient` testeable, categoría `HYDRO_HYDRATION_REMINDER` con acciones interactivas (`+250 ml` con `IntakeSource.notificationAction`, `Snooze`, `Pause today`), re-evaluación reactiva por cambios en `HydrationService`, `WatchSyncManager`, ciclo de app y `BGAppRefreshTask` (`com.ferrandini.hydro.app.reminder-refresh` + `UIBackgroundModes: ["fetch"]` en `Hydro/Info.plist`)
- [x] UI de configuración avanzada en `ReminderSettingsView` (enlazada desde `SettingsView`) y 241 claves `en`/`es` en `Localizable.xcstrings`
- [x] Suite `HydroTests/ReminderEngineTests.swift` con `MockNotificationCenterClient` (63/63 tests verdes en 12 suites)

### Fase 4: Evolución UX/UI *(Completada y verificada)*
- [x] Extender `StatisticsEngine` con `HistoryTimeRange` (`.sevenDays`, `.thirtyDays`, `.twelveMonths`), `MonthStatistics`, `last12Months`, `yearlyComparison`, `CalendarDayCell` y `calendarMonthGrid(...)`
- [x] `ContentView`, `ProgressRingView`, `QuickAddButton` y `HydrationInsightCard`: escalado Dynamic Type (`@ScaledMetric`, `dynamicTypeSize.isAccessibilitySize`), áreas táctiles `>= 44×44 pt`, etiquetas/valores/pistas VoiceOver, toggle `@AppStorage("smartInsightsEnabled")` y acceso inline a `ContainersManagementView`
- [x] `HistoryView`, `HistoryCalendarCard` y `HourlyDistributionCard`: selector `7D / 30D / 12M`, gráfico Swift Charts por rango con `RuleMark`, calendario mensual interactivo (iconos + color + detalle de día al pulsar) y gráfico de distribución horaria 24h destacando `peakHours`
- [x] `SettingsView` reorganizado en 8 secciones HIG (`Daily Goal`, `Schedules`, `Reminders`, `Containers`, `Intelligence` con estado real de `HabitLearningEngine`, `Integrations` con estado real de `HydroWidget` y `WatchSyncManager` + etiquetas *Planned*, `Privacy`, `Data Management`)
- [x] 309 claves `en`+`es` en `Localizable.xcstrings` y tests en `IntelligenceEnginesTests` (`last12Months`, `yearlyComparison`, `calendarMonthGrid`), alcanzando 65/65 tests verdes en 12 suites

### Fase 5: Widgets Interactivos y Siri *(Completada y verificada)*
- [x] Almacén compartido SwiftData en App Group `group.com.ferrandini.hydro.app` (`HydroModelContainerFactory.sharedStoreURL()`, `migrateLegacyStoreIfNeeded`, `makeSharedAppContainer`) + `UserDefaults` compartidos (`HydroWidgetStore.migrateSharedPreferencesIfNeeded`, `.defaultAppStorage`) y `IntakeSource.siri`
- [x] `HydroWidgetSnapshot` enriquecido (`WidgetLogSummary`, `lastLog`, `recentLogs`, `paceStatus`, `expectedMl`, `deltaMl`) con compatibilidad retroactiva `Codable` y recarga limitada por presupuesto (`HydroWidgetStore.reloadWidgets(force:)`)
- [x] `HydroWidget`: lectura directa del almacén SwiftData compartido en `HydroTimelineProvider` + soporte para `.systemSmall`, `.systemMedium`, `.systemLarge` (botones interactivos `+250 ml`, `+500 ml`, `+750 ml` vía `LogWaterAmountIntent`) y Lock Screen (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`) con guarda `HYDRO_WIDGET_EXTENSION`
- [x] `AppIntents` y Siri (`Hydro/Intents/HydroAppIntents.swift`, `HydroShortcutsProvider.swift`, `en.lproj/AppShortcuts.strings`, `es.lproj/AppShortcuts.strings`): `LogWaterAmountIntent`, `Log250MlIntent`, `Log500MlIntent`, `Log750MlIntent`, `LogCustomWaterIntent`, `GetHydrationProgressIntent`, `GetRemainingWaterIntent` y 5 atajos en español e inglés
- [x] `SettingsView` actualizado con estado vivo de `Siri & Shortcuts`, 334 claves en `Localizable.xcstrings` y suite `HydroTests/WidgetAndIntentsTests.swift` (70/70 tests verdes en 13 suites)

### Fase 6: Apple Watch y HealthKit *(Completada y verificada)*
- [x] `HydroWatch` mejorado (`WatchContentView`, `WatchSettingsView`): indicador de ml restantes / meta alcanzada, acceso rápido garantizado `+250 ml` y `+500 ml` junto a recipientes activos y Corona Digital, y visualización/vaciado manual de `Pending Queue` (`pendingOperationsCount`)
- [x] Cola offline `WatchConnectivity` (`PendingSyncOperation` bajo `hydro.watchsync.pendingOps.v1`), coalescencia por UUID (`coalescingPendingOperations`), vaciado automático al reconectar y resolución de conflictos por `updatedAt` + tombstones `[UUID: Date]`
- [x] Integración `HealthKit` (`Hydro/HealthKit/HealthKitService.swift`, `IntakeSource.healthKitExternal`): `HealthKitClientProtocol` (`SystemHealthKitClient` / `NoopHealthKitClient`), toggle opt-in (`isHealthKitEnabled = false` por defecto), visibilidad separada de permisos lectura/escritura, exportación deduplicada (`HKMetadataKeySyncIdentifier`, `HKMetadataKeySyncVersion`, `HydroOrigin`), importación externa sin bucles (`HealthKitSyncLedger`) y soporte offline/denegado sin fallos
- [x] Entitlement `com.apple.developer.healthkit` en `Hydro/Hydro.entitlements`, `NSHealthShareUsageDescription` / `NSHealthUpdateUsageDescription` en `Hydro/Info.plist` + `en.lproj/InfoPlist.strings` y `es.lproj/InfoPlist.strings`, `HealthKitSettingsView` y enlace en vivo en `SettingsView`
- [x] 363 claves en `Localizable.xcstrings` y suite `HydroTests/HealthKitAndWatchSyncTests.swift` (76/76 tests verdes en 14 suites)

### Fase 7: Auditoría Final y QA *(Completada — pendiente validación en dispositivo físico)*
- [x] Revisión funcional y técnica completa de las 13 áreas y todos los targets (`Hydro`, `HydroWidget`, `HydroWatch`, `HydroTests`)
- [x] Corrección de deriva DST (±1h) en `HydrationPaceEngine.hourDate` y `ReminderNotificationManager.pauseForToday` usando `calendar.date(bySettingHour:minute:second:of:)`
- [x] Corrección de selectores de horario en `SettingsView` (`0..<24`) preservando ventanas nocturnas (`22:00...06:00`)
- [x] Limpieza de concurrencia estricta (`-strict-concurrency=complete`): eliminación de `#MutableGlobalVariable` y warnings en `deinit`
- [x] Nueva suite `HydroTests/Phase7EdgeCaseTests.swift` cubriendo DST (`23h`/`25h`), cambio de día (`23:59 → 00:01`) y persistencia real en disco tras reinicio simulado (**80/80 tests** en **15 suites**), ampliada en `HydroTests/HydroMigrationTests.swift` hasta **86/86 tests** en **15 suites** con pruebas de incorporación automática al arrancar (`legacyCandidateStoreURLs` en App Group y sandbox, replay `-wal` mediante `PRAGMA wal_checkpoint(TRUNCATE);` en copia temporal, recuperación `.v1backup` y migración por clave de las 19 preferencias compartidas incluso con `hydro.sharedPreferences.migrated.v1` ya activo)
- [x] Compilación `xcodebuild` verificada en `Hydro`, `HydroWidget`, `HydroWatch` y `HydroTests` (`BUILD SUCCEEDED` / `TEST BUILD SUCCEEDED`), `swift build`, `xcstringstool` y `plutil -lint`
- [x] Informe final emitido en `HYDRO_2_FINAL_REPORT.md`
- [ ] Validación manual en dispositivo físico (Siri voz en vivo, emparejamiento físico Watch, `HKHealthStore` real, renderizado WidgetKit, entrega real `UNNotification`/`BGAppRefreshTask`, VoiceOver en pantalla)

### Siguientes mejoras post-2.0 (Backlog)
Detalle completo de alcance, dependencias, consideraciones técnicas y criterios de aceptación en [docs/BACKLOG.md](file:///Users/aferrandini/Downloads/Test/docs/BACKLOG.md):
- [x] **P1 — Complicaciones y Smart Stack en Apple Watch:** Extensión WidgetKit watchOS (`HydroWatchWidget`) para `.accessoryCircular`, `.accessoryCorner`, `.accessoryInline`, `.accessoryRectangular` (Smart Stack interactivo `+250 ml` vía `LogWatch250MlIntent`), Watch App Group `Hydro.store` + `WatchSyncPendingStore` y suite `WatchWidgetAndComplicationsTests` (`97/97` tests verdes en `17` suites; pendiente validación visual en Watch físico)
- [x] **P2 — Sincronización de recipientes personalizados iPhone ↔ Apple Watch:** Sincronización autoritativa `iPhone → Apple Watch` del catálogo `CustomContainer` (`WatchCustomContainerDTO`, `PendingSyncOperation.containerCatalog`, `WatchSyncMerger.mergeContainers` con deduplicación por `UUID` y `presetKey`, `WatchContentView` / `WatchSettingsView`) y suite `HydroTests/ContainerSyncTests.swift` (**102/102** tests verdes en **18** suites; sin cambios en `HydroSchemaV2`)
- [x] **P3 — Meta diaria adaptativa por entrenamiento y clima:** `AdaptiveGoalEngine`, `WeatherContextService` (`WeatherKit` + `CoreLocation`), `AdaptiveGoalCoordinator` (caché 60 min y reseteo a `00:00` sin alterar `baseDailyGoalMl`), `HKWorkout` en `HealthKitService`, `AdaptiveGoalSettingsView` + banner en `HydrationInsightCard`, `HydroWidgetStore.effectiveDailyGoalMl(...)` y suite `HydroTests/AdaptiveGoalEngineTests.swift` (**109/109** tests verdes en **19** suites; cero prompts automáticos al arrancar)
- [x] **P4 — Exportación de datos (CSV / JSON) y copia/sincronización en iCloud (CloudKit):** `DataExportService` (CSV RFC 4180 con protección contra *formula injection*, JSON `HydroBackupDocument` `schemaVersion: 1`, `importJSONBackup` idempotente sin duplicados), `CloudKitSyncService` (`iCloud.com.ferrandini.hydro.app` opt-in con fallback automático a `Hydro.store` local), `DataBackupView` (`.fileExporter` / `ShareLink` / `.fileImporter`), defaults compatibles con CloudKit en `WaterLog`/`CustomContainer` y suite `HydroTests/DataExportAndCloudKitTests.swift` (**115/115** tests verdes en **20** suites)
- [x] **P5 — Soporte dual de unidades (`ml` / `L` / `fl oz`) y modo StandBy:** `HydrationVolumeFormatter` (`VolumeUnitPreference` `.automatic` / `.metric` / `.milliliters` / `.fluidOuncesUS`, conversión exacta US `29.5735295625 ml/fl oz`, almacenamiento canónico invariante en `ml`), sync de `preferredVolumeUnit` vía App Group y `WatchSyncPayload`, `VolumeInputUnitAppEnum` en Siri (`LogCustomWaterIntent`), modo StandBy / Night Mode en `HydroWidgetView`/`WaterGlassView` y suite `HydroTests/UnitSupportTests.swift` (**123/123** tests verdes en **21** suites)

---

## 3. Hitos (Milestones)

| Hito | Fases incluidas | Criterio de salida | Estado |
| :--- | :--- | :--- | :---: |
| **M0 — Línea Base Auditada** | Fase 0 | `PROJECT_AUDIT.md` y `PROJECT_STATUS.md` validados sin cambios de código | 🟢 Completado |
| **M1 — Núcleo Consolidado** | Fase 1 | `SchemaV1→V2`, `HydrationService`, Undo seguro, `CustomContainer`, bugs v1.2 corregidos, 48/48 tests verdes | 🟢 Completado |
| **M2 — Motor de Inteligencia Local** | Fase 2 | `HydrationPaceEngine`, `HabitLearningEngine`, `GoalPredictionEngine`, `StatisticsEngine`, `HydrationInsightCard`, 57/57 tests | 🟢 Completado |
| **M3 — Recordatorios Inteligentes** | Fase 3 | `ReminderConfiguration`, `ReminderEngine`, `ReminderNotificationManager` (`BGAppRefreshTask` + acciones), `ReminderSettingsView`, 63/63 tests | 🟢 Completado |
| **M4 — Evolución UX/UI** | Fase 4 | `7D/30D/12M`, `HistoryCalendarCard`, `HourlyDistributionCard`, Settings 8 secciones, Dynamic Type + VoiceOver, 65/65 tests | 🟢 Completado |
| **M5 — Widgets Interactivos & Siri** | Fase 5 | App Group `.store`, Widgets Home/Lock Screen interactivos, `HydroAppIntents` + `HydroShortcutsProvider` (`es`/`en`), 70/70 tests | 🟢 Completado |
| **M6 — Apple Watch Offline & HealthKit** | Fase 6 | Cola offline `WatchConnectivity`, conflictos `updatedAt`, `HealthKitService` opt-in sin bucles, `HealthKitSettingsView`, 76/76 tests | 🟢 Completado |
| **M7 — QA Final Hydro 2.0 (Pre-Hardware)** | Fase 7 | `xcodebuild` (4 targets), `swift test` 86/86, incorporación legacy App Group/Sandbox/WAL al arrancar, DST/medianoche/reinicio, strict concurrency y `HYDRO_2_FINAL_REPORT.md` | 🟢 Completado |

---

## 4. Riesgos y Bloqueadores Identificados

| Severidad | Riesgo / Bloqueador | Impacto | Estado / Mitigación |
| :---: | :--- | :--- | :--- |
| 🟢 **Resuelto** | Migración de SwiftData sin `VersionedSchema` y `try! ModelContainer` | Crash al lanzar si cambia el esquema en dispositivos con datos v1.x | `HydroSchemaV1` → `HydroSchemaV2`, `HydroMigrationPlan` y `HydroModelContainerFactory` implementados y probados en `HydroMigrationTests`. |
| 🟢 **Resuelto** | Acceso concurrente a SwiftData desde Widgets Interactivos y Siri Intents | `WaterLog` residía en el sandbox privado de la app iOS | Migrado al contenedor `group.com.ferrandini.hydro.app` (`Hydro.store`) con copia no destructiva desde `default.store` probada en `WidgetAndIntentsTests`. |
| 🟢 **Resuelto** | Poda no determinista de tombstones (`Set.suffix(500)`) en `WatchSyncManager` | Resurrección potencial de registros borrados | Reemplazado por `[UUID: Date]` (`hydro.watchsync.deletedTimestamps.v2`) con poda determinista por antigüedad y sync de `updatedAt`. |
| 🟡 **Media** | Cobertura automatizada parcial de targets `HydroWatch` y `HydroWidget` en `Package.swift` | `swift test` en macOS solo compila `Hydro`; UI Watch/Widget se valida vía `swiftc -typecheck` y `xcodebuild` | Mantener lógica de negocio en `HydrationCalculator` / `HydrationService` bajo `swift test` y añadir pruebas UI/host en Fase 3+. |
| 🟢 **Resuelto** | Sincronización de `CustomContainer` entre iPhone y Apple Watch | Los contenedores creados en iPhone no se replicaban al Apple Watch | Implementada replicación autoritativa `iPhone → Watch` vía `WatchCustomContainerDTO`, `PendingSyncOperation.containerCatalog`, `WatchSyncMerger.mergeContainers` (deduplicación por `presetKey`, monotonicidad por `containersUpdatedAt`), `WatchContentView`/`WatchSettingsView` y `ContainerSyncTests`. |
| 🟡 **Media** | Validación pendiente en hardware físico (Siri voz, Watch real, HealthKit real, WidgetKit en SpringBoard, notificaciones y VoiceOver en dispositivo) | Comportamiento real de frameworks del sistema no ejercitado fuera de simulador/mocks | Lista explícita de pruebas manuales en `HYDRO_2_FINAL_REPORT.md` sección 6 antes de distribución en App Store. |
| 🟢 **Bajo** | 1 warning restante en `-strict-concurrency=complete` (`ReminderNotificationManager.swift:203`) | Envío de `UNNotificationRequest` (tipo no-`Sendable` del SDK de Apple) + notas SwiftData `#Predicate`/`KeyPath` | Cero `#MutableGlobalVariable` o fugas de observadores en código propio; mantenido seguro bajo `@MainActor`. |
