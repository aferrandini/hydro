# Informe Final de Arquitectura y QA — Hydro 2.0

**Fecha:** 2026-12-09  
**Versión:** 2.0.0 (`v2.0.0` sobre línea base v1.2.0 tras Fases 0–7)  
**Plataformas objetivo:** iOS 17.0+ (`Hydro`, `HydroWidget`, `HydroTests`), watchOS 10.0+ (`HydroWatch`), macOS 14.0+ (librería y suite SPM `Package.swift`)  
**Estado de QA:** ✅ Verificación automatizada completada (`86/86` tests en `15` suites; `xcodebuild` verde en los 4 targets; 0 defectos bloqueantes). Requiere validación manual en dispositivo físico para capacidades de hardware/sistema descritas en la sección 6.

---

## 1. Funcionalidades implementadas (13 áreas verificadas)

1. **Registro de hidratación (`ContentView`, `CustomIntakeSheet`):** Anillo de progreso protagonista (`ProgressRingView`) con Dynamic Type (`@ScaledMetric`), botones rápidos dinámicos, entrada personalizada (`50...3000 ml`), selector retroactivo de fecha/hora y metadatos de origen (`IntakeSource`).
2. **Recipientes personalizados (`CustomContainer`, `ContainersManagementView`):** Modelo SwiftData persistente con seeding idempotente de 4 presets (`Glass` 250 ml, `Bottle` 500 ml, `Flask` 750 ml, `Mug` 350 ml), creación, edición, activación/desactivación, reordenamiento (`.onMove`) y borrado con confirmación.
3. **Edición, borrado y Undo seguro (`HydrationService`):** Edición completa de registros pasados y de hoy desde iOS y Apple Watch, confirmación antes de eliminar, recarga automática de widgets tras cualquier mutación (incluido historial) y Undo estricto (`undoLastLog`) con guardián de instantánea que rechaza revertir si el registro fue editado o modificado remotamente.
4. **Motor de ritmo (`HydrationPaceEngine`):** Cálculo determinista de ingesta esperada (`expectedMl = dailyGoalMl * elapsedFraction`), soporte de ventanas diurnas (`08:00...22:00`), de 24h (`start == end`) y nocturnas (`22:00...06:00`), tolerancias `PaceThresholds` (`+10%`, `-10%`, `-25%`, base mínima `150 ml`), clasificación en 4 estados (`.ahead`, `.onTrack`, `.slightlyBehind`, `.behind`) y manejo exacto de días DST (`23h` y `25h`) y zonas horarias.
5. **Aprendizaje de hábitos (`HabitLearningEngine`):** Análisis local (`minActiveDays = 5`, `minTotalLogs = 10`, `lookbackDays = 60`, `emaAlpha = 0.30`) de hora típica de inicio, distribución por franjas (`DaySlot`), promedios 24h, 3 horas pico, intervalos entre tomas, comparativa semana vs. fin de semana, EMA diaria y puntuación de confianza (`0.0...1.0`) con negativa estricta ante datos insuficientes.
6. **Predicción de objetivo (`GoalPredictionEngine`):** Estimación calmada de hora de cumplimiento dentro de la ventana activa combinando ritmo observado hoy + perfil histórico aprendido, con negativa estricta (`.insufficientData`) cuando faltan datos y sin presionar nunca al usuario a beber rápido.
7. **Recordatorios inteligentes (`ReminderConfiguration`, `ReminderEngine`, `ReminderNotificationManager`):** Modos `.smart` y `.manual`, días activos (`1...7`), horarios diurnos/nocturnos, intervalo mínimo (`30...180 min`), límite diario (`1...12`), duración de posponer (`15...120 min`), controles rápidos de posponer/pausar, cancelación automática al cumplir meta o ir `.ahead` en modo inteligente, categoría interactiva `HYDRO_HYDRATION_REMINDER` (`+250 ml`, `Snooze`, `Pause today`), y refresco en segundo plano `BGAppRefreshTask` (`com.ferrandini.hydro.app.reminder-refresh`).
8. **Historial y analíticas (`HistoryView`, `StatisticsEngine`, `HistoryCalendarCard`, `HourlyDistributionCard`):** Selector `7D / 30D / 12M`, gráficos Swift Charts con `RuleMark` de meta, distinción explícita entre `.noData`, `.belowGoal` y `.goalMet`, cumplimiento sobre días activos, racha actual y mejor racha, comparativas entre periodos, calendario mensual interactivo y gráfico de distribución horaria de 24h.
9. **Widgets interactivos (`HydroWidget`):** Almacén SwiftData compartido en App Group `group.com.ferrandini.hydro.app` + preferencias compartidas, snapshot enriquecido (`WidgetLogSummary`, `lastLog`, `recentLogs`, `paceStatus`), soporte `.systemSmall`, `.systemMedium`, `.systemLarge` (con botones interactivos `+250 ml`, `+500 ml`, `+750 ml` vía `LogWaterAmountIntent`) y Lock Screen (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`), con recarga controlada por presupuesto y reseteo a medianoche.
10. **Siri & App Intents (`HydroAppIntents`, `HydroShortcutsProvider`):** `LogWaterAmountIntent`, `Log250MlIntent`, `Log500MlIntent`, `Log750MlIntent`, `LogCustomWaterIntent` (con `ContainerPresetAppEnum`), `GetHydrationProgressIntent` y `GetRemainingWaterIntent` ejecutados vía `HydrationService`, más 5 atajos bilingües (`en.lproj/AppShortcuts.strings` y `es.lproj/AppShortcuts.strings`).
11. **Apple Watch (`HydroWatch` + `WatchSyncManager`):** Navegación vertical watchOS 10+ (`WatchContentView`, `WatchCustomIntakeView`, `WatchLogsView`, `WatchSettingsView`), ml restantes / meta alcanzada, accesos `+250 ml` y `+500 ml` garantizados junto a recipientes activos y Corona Digital, cola offline persistente `PendingSyncOperation` con coalescencia por `UUID`, contador `pendingOperationsCount` y resolución de conflictos por `updatedAt` y tombstones `[UUID: Date]`.
12. **Apple HealthKit (`HealthKitService`, `HealthKitSettingsView`):** Sincronización bidireccional estrictamente opt-in (`isHealthKitEnabled = false` por defecto) para `HKQuantityType(.dietaryWater)` con visibilidad separada de permisos lectura/escritura, prevención de duplicados/bucles (`HKMetadataKeySyncIdentifier`, `HKMetadataKeySyncVersion`, `HydroOrigin`, `HealthKitSyncLedger`, `IntakeSource.healthKitExternal`), entitlement `com.apple.developer.healthkit` y descripciones localizadas (`en`/`es`) en `InfoPlist.strings`.
13. **Ajustes HIG, Accesibilidad y Localización:** Pantalla `SettingsView` en 8 secciones HIG, soporte Dynamic Type y VoiceOver (`>= 44×44 pt`, etiquetas y pistas, estados con icono + color + texto) y **363 claves** en `Localizable.xcstrings` (`en` + `es` + reglas plurales).

---

## 2. Arquitectura final

Hydro 2.0 adopta una arquitectura **SwiftUI + SwiftData MV Modular** articulada alrededor de un servicio central de escritura/dominio (`HydrationService`) y motores puros sin estado (`HydrationCalculator`, `Hydro/Intelligence/`, `ReminderEngine`, `WatchSyncMerger`):

```
                 ┌────────────────────────────────────────────────────────┐
                 │                 Núcleo Compartido Hydro                │
                 │  • Models: HydroSchemaV1/V2, WaterLog, CustomContainer │
                 │  • Services: HydrationService, HydrationCalculator     │
                 │  • Intelligence: Pace, Habit, GoalPrediction, Stats    │
                 │  • Reminders: Configuration, Engine, NotificationMgr   │
                 │  • Intents: HydroIntentExecutor, HydroShortcutsProvider│
                 │  • Sync & Health: WatchSyncManager/Payload, HealthKit  │
                 │  • Theme & L10n: HydroTheme, Localization (.xcstrings) │
                 └───────────┬───────────────────────────────┬────────────┘
                             │                               │
       ┌─────────────────────▼───────────┐   ┌───────────────▼────────────────┐
       │         Hydro (iOS 17+)         │   │     HydroWatch (watchOS 10+)   │
       │  • App Group Hydro.store +      │◄─►│  • Store local + WatchSyncMgr  │
       │    UserDefaults compartidos     │WC │  • PendingSyncOperation queue  │
       │  • MainTabView (Hoy/Hist/Aj.)   │   │  • WatchMainView (.verticalPage│
       └──────────────┬──────────────────┘   └────────────────────────────────┘
                      │ App Group (group.com.ferrandini.hydro.app)
       ┌──────────────▼──────────────────┐
       │      HydroWidget (WidgetKit)    │  (-D HYDRO_WIDGET_EXTENSION)
       │  • HydroProgressWidget          │
       │  • Small/Med/Large + Lock Screen│
       │  • Interactive LogWater Intent  │
       └─────────────────────────────────┘
```

### Decisiones estructurales clave
- **Migración no destructiva V1 → V2, App Group e incorporación automática al arrancar:** `HydroSchemaV1` conserva el modelo legacy intacto; `HydroMigrationPlan` migra de forma ligera a `HydroSchemaV2` (`WaterLog` extendido + `CustomContainer`). En iOS, `HydroModelContainerFactory.makeSharedAppContainer(defaults: HydroWidgetStore.sharedDefaults())` cubre los tres escenarios al arrancar: (A) copia `default.store` (+ `-wal`/`-shm`) hacia `<AppGroup>/Library/Application Support/Hydro.store` si aún no existe; (B) ejecuta `incorporateAllLegacyStoresIfNeeded(into:)` escaneando **tanto** `<AppGroup>/Library/Application Support/` (`default.store` + otros `*.store` distintos de `Hydro.store`/`.v1backup`, priorizados primero para instalaciones previas con App Group automático) **como** el sandbox privado (`default.store`, `<BundleID>/default.store` y otros `*.store`), leyendo por copia temporal (`makeContainer` + lector `SQLite3` en copia temporal desechable con `SQLITE_OPEN_READWRITE` y `PRAGMA wal_checkpoint(TRUNCATE);` si `makeContainer` falla o devuelve `0` registros para no perder tramas `-wal` sin confirmar), deduplicando por `UUID`/`presetKey`, normalizando `source` vacío a `ios_app` y guardando marcas idempotentes `hydro.legacyStore.incorporated.v2.<base64Path>`; y (C) recupera almacenes sin versionar moviéndolos a `.v1backup` y reinsertando sus registros en un almacén V2 limpio. Además, `HydroWidgetStore.migrateSharedPreferencesIfNeeded()` copia por clave cualquiera de las 19 preferencias compartidas faltantes (incluso si `hydro.sharedPreferences.migrated.v1` ya estaba activo) sin sobrescribir valores nuevos en `sharedDefaults()`, y `HydroApp.init()` fuerza un refresco inicial de `HydroWidgetSnapshot`.
- **Embudo único de mutación (`HydrationService`):** Todas las escrituras desde iOS, Watch, Widget Intents, Siri y acciones de notificación pasan por `HydrationService` (`@MainActor`), garantizando validación, refresco de `HydroWidgetStore`, emisión de eventos a `WatchSyncManager`, re-evaluación de `ReminderNotificationManager` y exportación opt-in a `HealthKitService`.
- **Motores puros y clientes inyectables:** `HydrationLogSample`, `NotificationCenterClient` y `HealthKitClientProtocol` permiten probar determinísticamente la lógica de inteligencia, notificaciones y HealthKit sin depender de UI ni hardware.

---

## 3. Archivos principales (por target/módulo)

- **Configuración & Empaquetado:** `Hydro.xcodeproj/project.pbxproj`, `Package.swift`, `Hydro/Hydro.entitlements`, `HydroWidget/HydroWidget.entitlements`, `Hydro/Info.plist`, `HydroWatch/Info.plist`, `HydroWidget/Info.plist`, `HydroTests/Info.plist`, esquemas `Hydro`, `HydroWatch`, `HydroWidget`, `HydroTests`.
- **Modelos y Migración (`Hydro/Models/`):** `HydroSchema.swift`, `WaterLog.swift`, `CustomContainer.swift`.
- **Servicios y Tema (`Hydro/Services/`, `Hydro/Theme/`):** `HydrationCalculator.swift`, `HydrationService.swift`, `HydroTheme.swift`.
- **Motor de Inteligencia (`Hydro/Intelligence/`):** `HydrationLogSample.swift`, `HydrationPaceEngine.swift`, `HabitLearningEngine.swift`, `GoalPredictionEngine.swift`, `StatisticsEngine.swift`.
- **Recordatorios (`Hydro/Reminders/` + legacy):** `ReminderConfiguration.swift`, `ReminderEngine.swift`, `ReminderNotificationManager.swift`, `Hydro/ReminderScheduler.swift`.
- **Intents, Siri y Widgets (`Hydro/Intents/`, `Hydro/WidgetShared/`, `HydroWidget/`):** `HydroAppIntents.swift`, `HydroShortcutsProvider.swift`, `HydroWidgetData.swift`, `HydroWidget.swift`, `HydroWidgetView.swift`, `WaterGlassView.swift`.
- **Sincronización y Salud (`Hydro/Sync/`, `Hydro/HealthKit/`):** `WatchSyncPayload.swift`, `WatchSyncManager.swift`, `HealthKitService.swift`.
- **Vistas y Componentes iOS (`Hydro/Views/`, `Hydro/Components/`):** `HydroApp.swift`, `ContentView.swift`, `HistoryView.swift`, `SettingsView.swift`, `ContainersManagementView.swift`, `ReminderSettingsView.swift`, `HealthKitSettingsView.swift`, `ProgressRingView.swift`, `QuickAddButton.swift`, `CustomIntakeSheet.swift`, `HydrationInsightCard.swift`, `HistoryCalendarCard.swift`, `HourlyDistributionCard.swift`.
- **Apple Watch (`HydroWatch/`):** `HydroWatchApp.swift`, `WatchContentView.swift`, `WatchCustomIntakeView.swift`, `WatchLogsView.swift`, `WatchSettingsView.swift`.
- **Localización:** `Hydro/Localization.swift`, `Hydro/Localizable.xcstrings` (363 claves), `Hydro/en.lproj/{AppShortcuts,InfoPlist}.strings`, `Hydro/es.lproj/{AppShortcuts,InfoPlist}.strings`.
- **Suite de Pruebas (`HydroTests/`):** 15 archivos/suites (`WaterLogModelTests`, `HydrationCalculationTests`, `SwiftDataCRUDTests`, `DateGroupingTests`, `LocalizationTests`, `HydroWidgetDataTests`, `ReminderSchedulerTests`, `WatchSyncPayloadTests`, `HydrationServiceTests`, `HydroMigrationTests`, `IntelligenceEnginesTests`, `ReminderEngineTests`, `WidgetAndIntentsTests`, `HealthKitAndWatchSyncTests`, `Phase7EdgeCaseTests`).

---

## 4. Tests ejecutados y resultados

Verificaciones ejecutadas tras las últimas ediciones (Fase 7 + incorporación automática de datos legacy al arrancar; 0 errores):

| Verificación | Comando / Entorno | Resultado |
| :--- | :--- | :--- |
| **Pruebas unitarias SPM** | `swift test` (Xcode 27.2 toolchain) | ✅ **86 / 86 tests pasaron en 15 suites** (`1.456s`) |
| **Compilación Xcode iOS App** | `xcodebuild` esquema `Hydro` (`iOS Simulator`, `CODE_SIGNING_ALLOWED=NO`) | ✅ **BUILD SUCCEEDED** (0 warnings Swift/Clang; SSU NLU `en`+`es` compilado) |
| **Compilación Xcode Widget** | `xcodebuild` esquema `HydroWidget` (`iOS Simulator`, `CODE_SIGNING_ALLOWED=NO`) | ✅ **BUILD SUCCEEDED** (0 warnings Swift/Clang) |
| **Compilación Xcode Watch** | `xcodebuild` esquema `HydroWatch` (`watchOS Simulator`, `CODE_SIGNING_ALLOWED=NO`) | ✅ **BUILD SUCCEEDED** (0 warnings Swift/Clang) |
| **Compilación Xcode Tests** | `xcodebuild` esquema `HydroTests` (`build-for-testing`, `CODE_SIGNING_ALLOWED=NO`) | ✅ **TEST BUILD SUCCEEDED** (0 warnings Swift/Clang) |
| **Compilación SPM** | `swift build` (`Package.swift`) | ✅ **Clean build** (`4.72s`, 0 warnings, 0 errors) |
| **Concurrencia estricta Swift 6** | `swift build -Xswiftc -strict-concurrency=complete` | ✅ **Compila limpio** (`32.96s`); 0 `#MutableGlobalVariable` / `deinit` (solo 1 warning restante en `ReminderNotificationManager.swift:203` + notas SDK SwiftData) |
| **Catálogo de cadenas** | `xcrun xcstringstool compile Hydro/Localizable.xcstrings --dry-run` | ✅ **OK** (363 claves, 100% `en` + `es` + plurales) |
| **Validación Plist / Project** | `plutil -lint` sobre `project.pbxproj`, 2 `.entitlements`, 4 `Info.plist` y 4 `.strings` | ✅ **Todos OK** |

---

## 5. Problemas encontrados y resueltos en Fase 7

Durante la auditoría final de Fase 7 (`#64` → `#65` → `#66`) se detectaron y corrigieron los siguientes problemas reales:

1. **Deriva de ±1h en días de cambio horario DST (`23h` y `25h`):**
   - `HydrationPaceEngine.hourDate(...)` y `ReminderNotificationManager.pauseForToday(...)` usaban `calendar.date(byAdding: .hour, value: ...)` sobre `startOfDay`, desplazando la hora de reloj en días DST (p. ej. `2026-03-29` y `2026-10-25` en `Europe/Madrid`).
   - **Solución:** Sustituidos por `calendar.date(bySettingHour:minute:second:of:)` (con fallback por `DateComponents`), preservando las horas exactas de reloj en días de 23h y 25h.
2. **Pérdida de horarios nocturnos en `SettingsView`:**
   - Los selectores `Day Starts` / `Day Ends` de `SettingsView` restringían los rangos a `0..<23` / `1..<24` y forzaban `startHour < endHour`, rompiendo horarios nocturnos (ej. `22:00...06:00`) configurados en `ReminderSettingsView`.
   - **Solución:** Ambos pickers en `SettingsView` permiten `0..<24` sin forzar `startHour < endHour`.
3. **Warnings de concurrencia estricta (`-strict-concurrency=complete`):**
   - Eliminados todos los warnings `#MutableGlobalVariable` en `HydroSchemaV1`/`HydroSchemaV2` (`versionIdentifier`) y `HydroAppIntents` (`title`, `description`, `openAppWhenRun`), así como los warnings de observadores en `deinit` (`HydrationService`, `HealthKitService`, `ReminderNotificationManager`).
4. **Cobertura automatizada de casos límite críticos (`HydroTests/Phase7EdgeCaseTests.swift`):**
   - Añadida nueva suite cubriendo transiciones DST (`2026-03-29` 23h y `2026-10-25` 25h), cambio de día a medianoche (`23:59` → `00:01`) y persistencia real en disco SQLite + `UserDefaults` tras reinicio simulado completo de contenedores y servicios.

---

## 6. Limitaciones y verificación manual requerida en dispositivo físico

Por ejecutarse en un entorno automatizado sin hardware emparejado ni sesión interactiva de UI en dispositivo real, **NO se han ejecutado en hardware físico** y requieren verificación manual antes del lanzamiento en App Store:

1. **Reconocimiento de voz Siri y Atajos en vivo:** Validar invocación por voz de los 5 atajos en español e inglés (`AppShortcuts.strings`) sobre iOS real.
2. **Emparejamiento físico iPhone ↔ Apple Watch (`WCSession`):** Probar `sendMessage`, `transferUserInfo`, `updateApplicationContext` y vaciado real de `PendingSyncOperation` en segundo plano entre un iPhone y un Apple Watch emparejados.
3. **Base de datos Apple Health (`HKHealthStore`):** Probar diálogos del sistema iOS para `dietaryWater`, escritura real en la app Salud, edición/borrado en Salud e importación desde aplicaciones de terceros reales.
4. **Renderizado vivo de `WidgetKit`:** Validar widgets `.systemSmall`, `.systemMedium`, `.systemLarge` (pulsación real de botones `Button(intent:)`) y Lock Screen en SpringBoard real.
5. **Entrega real de notificaciones y `BGAppRefreshTask`:** Verificar recepción de `UNNotification` en pantalla bloqueada, ejecución de acciones (`+250 ml`, `Snooze`, `Pause today`) y disparos en segundo plano de `com.ferrandini.hydro.app.reminder-refresh`.
6. **Inspección visual y accesibilidad en dispositivo:** Recorrido real con VoiceOver, tamaño Dynamic Type XXXL, Light/Dark Mode y dispositivos de 375pt / 393pt / 430pt (iPhone) y 41mm–46mm (Apple Watch).

---

## 7. Riesgos conocidos

- **Aviso de concurrencia restante en SDK (`ReminderNotificationManager.swift:203`):** Queda 1 warning bajo `-strict-concurrency=complete` al enviar `UNNotificationRequest` (tipo no-`Sendable` de `UserNotifications` de Apple) en la llamada `await client.add(request)`, junto con notas informativas de expansión de macros `#Predicate`/`KeyPath` de SwiftData.
- **Catálogo `CustomContainer` no sincronizado entre iPhone y Watch:** Los registros `WaterLog` sí transportan `containerID`, `containerIconOverride` y `containerColorHex` vía `WatchWaterLogDTO`, pero las definiciones de `CustomContainer` creadas por el usuario en iPhone aún no se replican automáticamente a la tabla `CustomContainer` del Watch.
- **Host de pruebas `Package.swift` en macOS:** `swift test` ejecuta toda la lógica compartida sobre macOS (`86/86`), mientras que `HydroWatch` y `HydroWidget` se validan mediante compilación `xcodebuild` y `swiftc -typecheck`; aún no existen tests de UI (`XCUITest`) automatizados corriendo dentro de un simulador iOS/watchOS hospedado.

---

## 8. Recomendaciones futuras (Hoja de ruta Post-2.0)

1. **Sincronización bidireccional del catálogo `CustomContainer`:** Incluir un snapshot ligero de `CustomContainer` en `WatchSyncPayload` para mantener los botones rápidos sincronizados entre iPhone y Apple Watch.
2. **Extensión de esquema `SchemaV3`:** Incorporar tipo de bebida, multiplicador de hidratación (`hydrationFactor`) y notas opcionales en `WaterLog`.
3. **Complicaciones y Smart Stack en watchOS:** Añadir una extensión `WidgetKit` dedicada para `HydroWatch` reutilizando `HydroWidgetData` / `HydrationCalculator`.
4. **Exportación de datos:** Añadir exportación en formatos CSV y JSON desde la sección `Data Management` de `SettingsView`.
5. **Automatización UI (`XCUITest`) en CI:** Añadir un plan de pruebas Xcode con `HydroTests` hospedados + pruebas UI de accesibilidad y snapshots para iPhone y Apple Watch.
