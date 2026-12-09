# Auditoría Técnica — Hydro (Fase 0 hacia Hydro 2.0)

**Fecha de auditoría:** 2026-12-09  
**Versión auditada:** 1.2.0 (`MARKETING_VERSION = 1.0`, `CURRENT_PROJECT_VERSION = 1` en `project.pbxproj`)  
**Plataformas objetivo:** iOS 17.0+ (`Hydro`, `HydroWidget`, `HydroTests`), watchOS 10.0+ (`HydroWatch`), macOS 14.0+ (solo librería/tests SPM en `Package.swift`)  
**Alcance:** Inspección integral de código fuente, proyecto Xcode, Swift Package Manager, entitlements, `Info.plist`, esquemas, localización, tests y documentación sin modificaciones de código.

---

## 1. Arquitectura actual

Hydro implementa actualmente una arquitectura **SwiftUI + SwiftData Model-View (MV)** distribuida en **4 targets de Xcode** (`Hydro.xcodeproj`) y un paquete Swift (`Package.swift`) para pruebas rápidas en macOS:

```
                   ┌────────────────────────────────────────────────┐
                   │              Núcleo Compartido                 │
                   │  - Hydro/Models/WaterLog.swift (@Model)        │
                   │  - Hydro/Localization.swift + .xcstrings       │
                   │  - Hydro/Sync/WatchSyncPayload.swift           │
                   │  - Hydro/Sync/WatchSyncManager.swift           │
                   └──────────┬───────────────────────────┬─────────┘
                              │                           │
         ┌────────────────────▼──────────┐   ┌────────────▼──────────────────┐
         │       Hydro (iOS 17.0+)       │   │   HydroWatch (watchOS 10.0+)  │
         │       Hydro/HydroApp.swift    │◄─►│  HydroWatch/HydroWatchApp     │
         │  - MainTabView (Hoy/Hist/Aj.) │WC │  - WatchMainView (vertical)   │
         │  - ReminderScheduler          │   │  - Digital Crown + Sync UI    │
         │  - HydroWidgetStore (writer)  │   └───────────────────────────────┘
         └────────────┬──────────────────┘
                      │ App Group UserDefaults (group.com.ferrandini.hydro.app)
         ┌────────────▼──────────────────┐
         │   HydroWidget (WidgetKit)     │
         │  - HydroWidgetBundle          │
         │  - HydroProgressWidget        │
         │  - HydroWidgetStore (reader)  │
         └───────────────────────────────┘
```

### Patrones y flujo de datos actuales
- **Modelo-Vista declarativo (MV):** No existen `ViewModel`s dedicados. Las vistas principales (`ContentView`, `HistoryView`, `SettingsView`, `WatchContentView`, `WatchLogsView`) consultan SwiftData directamente mediante `@Query(sort: \WaterLog.timestamp, order: .reverse)` y realizan escrituras directas sobre `@Environment(\.modelContext)`.
- **Gestión de estado global:**
  - Preferencias de usuario persistidas en `UserDefaults.standard` mediante `@AppStorage`: `dailyGoalMl` (`2000.0`), `remindersEnabled` (`false`), `reminderStartHour` (`8`), `reminderEndHour` (`22`).
  - Estado de sincronización Watch en `WatchSyncManager.shared` (`@MainActor`, `ObservableObject`, `WCSessionDelegate`) con claves propias en `UserDefaults`: `hydro.watchsync.deletedIDs.v1` y `hydro.watchsync.goalUpdatedAt.v1`.
  - Estado compartido hacia WidgetKit mediante `HydroWidgetStore`, que serializa `HydroWidgetSnapshot` en JSON dentro de `UserDefaults(suiteName: "group.com.ferrandini.hydro.app")` bajo la clave `hydro.widget.snapshot.v1`.
- **Navegación iOS (`MainTabView` en `Hydro/HydroApp.swift`):** `TabView` de 3 pestañas (`Today` → `ContentView`, `History` → `HistoryView`, `Settings` → `SettingsView`), cada una envuelta en su propio `NavigationStack`.
- **Navegación watchOS (`WatchMainView` en `HydroWatch/HydroWatchApp.swift`):** `TabView` con `.tabViewStyle(.verticalPage)` de 3 páginas (`WatchContentView` → `WatchLogsView` → `WatchSettingsView`), más hoja modal `WatchCustomIntakeView`.
- **Sincronización Watch (`Hydro/Sync/`):** Comunicación híbrida por `WCSession`: `sendMessage` si `isReachable == true` (con fallback a `transferUserInfo`), `transferUserInfo` en segundo plano y `updateApplicationContext` para instantáneas completas.
- **Notificaciones locales (`Hydro/ReminderScheduler.swift`):** Enum estático sin estado que gestiona hasta 24 solicitudes `UNCalendarNotificationTrigger` recurrentes a la hora en punto (`minute = 0`) con prefijo `hydro.hydration.reminder.<hora>`.

---

## 2. Estructura de archivos

El repositorio cuenta con **64 archivos** bajo control del proyecto (excluyendo metadatos ocultos):

### 2.1 Configuración de proyecto, SPM, esquemas, Info.plist y entitlements
| Archivo | Propósito y configuración clave |
| :--- | :--- |
| `Hydro.xcodeproj/project.pbxproj` | 4 targets (`Hydro`, `HydroWidget`, `HydroWatch`, `HydroTests`), `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `SWIFT_VERSION = 5.0`, `DEVELOPMENT_TEAM = AFZ4E727G4`, `knownRegions = (en, es, Base)`. |
| `Package.swift` | `swift-tools-version: 5.9`, `defaultLocalization: "en"`, plataformas `.iOS(.v17)` y `.macOS(.v14)`. Expone librería `Hydro` (excluye `Info.plist`, `Assets.xcassets`, `Hydro.entitlements`, `HydroWatch/`, `HydroWidget/`) y `HydroTests`. |
| `Hydro.xcodeproj/xcshareddata/xcschemes/Hydro.xcscheme` | Esquema principal iOS + `HydroTests` en `TestAction`. |
| `Hydro.xcodeproj/xcshareddata/xcschemes/HydroWatch.xcscheme` | Esquema watchOS (`HydroWatch.app` + dependencia `Hydro.app`). |
| `Hydro.xcodeproj/xcshareddata/xcschemes/HydroWidget.xcscheme` | Esquema de extensión WidgetKit (`wasCreatedForAppExtension = "YES"`, `launchAutomaticallySubstyle = "2"`). |
| `Hydro.xcodeproj/xcshareddata/xcschemes/HydroTests.xcscheme` | Esquema dedicado para tests unitarios. |
| `Hydro/Hydro.entitlements` | `com.apple.security.application-groups`: `["group.com.ferrandini.hydro.app"]`. |
| `HydroWidget/HydroWidget.entitlements` | `com.apple.security.application-groups`: `["group.com.ferrandini.hydro.app"]`. |
| `Hydro/Info.plist` | `CFBundleDisplayName = Hydro`, versión `1.0` (`1`), `LSRequiresIPhoneOS = true`, solo Portrait en iPhone (todas las orientaciones en iPad). |
| `HydroWatch/Info.plist` | `WKApplication = true`, `WKCompanionAppBundleIdentifier = com.ferrandini.hydro.app`, versión `1.0` (`1`). |
| `HydroWidget/Info.plist` | `NSExtensionPointIdentifier = com.apple.widgetkit-extension`, versión `1.0` (`1`). |
| `HydroTests/Info.plist` | Plist estándar de bundle de pruebas (`PRODUCT_BUNDLE_IDENTIFIER = com.hydro.app.tests`). |

### 2.2 Código fuente iOS (`Hydro/`)
| Archivo | Líneas | Responsabilidad |
| :--- | :---: | :--- |
| `Hydro/HydroApp.swift` | 127 | `@main` (protegido `#if !SWIFT_PACKAGE`), `ModelContainer(for: WaterLog.self)`, `MainTabView`, ciclo `scenePhase`, helpers multiplataforma `Color`. |
| `Hydro/Models/WaterLog.swift` | 150 | Modelo SwiftData `@Model final class WaterLog`, helpers de formato/iconos/total diario y enum `ContainerPreset`. |
| `Hydro/Localization.swift` | 51 | `HydroBundle.current` (`Bundle.module` vs `Bundle.main`) y helper `L10n` (`string`, `dynamic`, `localizedBundle`). |
| `Hydro/Localizable.xcstrings` | 1863 | String Catalog con `sourceLanguage: "en"`, **113 claves**, 100% traducidas a `es` con reglas plurales. |
| `Hydro/ReminderScheduler.swift` | 146 | Cálculo de franjas horarias (diurnas y nocturnas), construcción de `UNNotificationRequest` y permisos/programación en `UNUserNotificationCenter`. |
| `Hydro/Sync/WatchSyncPayload.swift` | 187 | `WatchWaterLogDTO`, `WatchSyncPayload` (Codable ISO-8601) y motor puro `WatchSyncMerger`. |
| `Hydro/Sync/WatchSyncManager.swift` | 328 | Singleton `@MainActor` `WCSessionDelegate` con tombstones en `UserDefaults` y puente hacia `HydroWidgetStore`. |
| `Hydro/WidgetShared/HydroWidgetData.swift` | 92 | `HydroWidgetSnapshot` y `HydroWidgetStore` (App Group `group.com.ferrandini.hydro.app`). |
| `Hydro/Views/ContentView.swift` | 358 | Dashboard Hoy: fecha, `ProgressRingView`, banner de meta cumplida, botones rápidos (+250/+500/+750/Custom), lista de hoy. |
| `Hydro/Views/HistoryView.swift` | 406 | Gráfico Swift Charts de 7 días (`BarMark` + `RuleMark`), tarjetas de métricas semanales, historial agrupado por día con borrado. |
| `Hydro/Views/SettingsView.swift` | 361 | Meta diaria (Slider/Stepper/presets), recordatorios horarios, guía de recipientes, gestión/borrado total de datos, Acerca de. |
| `Hydro/Components/ProgressRingView.swift` | 120 | Anillo circular animado (`AngularGradient`, `.numericText()`, accesibilidad VoiceOver). |
| `Hydro/Components/QuickAddButton.swift` | 78 | Botón cápsula de registro rápido con `BouncyButtonStyle` y `.sensoryFeedback`. |
| `Hydro/Components/CustomIntakeSheet.swift` | 188 | Hoja modal para volumen personalizado (`Slider` 50–2000, botones delta 50–3000), selector de recipiente y `DatePicker` retroactivo. |
| `Hydro/Assets.xcassets/` | — | `AppIcon` (PNG fijo 75%), `AccentColor`, `HydroBlue`, `HydroCyan`, `HydroSuccess`, `HydroTeal`. |

### 2.3 Código fuente watchOS (`HydroWatch/`) y WidgetKit (`HydroWidget/`)
| Archivo | Líneas | Responsabilidad |
| :--- | :---: | :--- |
| `HydroWatch/HydroWatchApp.swift` | 50 | `@main` watchOS, `ModelContainer(for: WaterLog.self)`, `WatchMainView` con `TabView(.verticalPage)`. |
| `HydroWatch/Views/WatchContentView.swift` | 204 | Anillo compacto (`118x118`), insignia meta alcanzada, botones `+250/+500/+750` y acceso a `WatchCustomIntakeView`. |
| `HydroWatch/Views/WatchCustomIntakeView.swift` | 152 | Selector de volumen con Digital Crown (50–2000 ml, paso 25 ml), `+/- 50 ml` y grid de `ContainerPreset`. |
| `HydroWatch/Views/WatchLogsView.swift` | 87 | Lista de registros de hoy en Watch con `.onDelete` sincronizado vía `WatchSyncManager`. |
| `HydroWatch/Views/WatchSettingsView.swift` | 139 | Meta diaria con Digital Crown (500–5000 ml), presets y panel de estado `iPhone Sync`. |
| `HydroWatch/Assets.xcassets/` | — | `AppIcon` y `AccentColor` propios de Watch. |
| `HydroWidget/HydroWidget.swift` | 59 | `HydroTimelineEntry`, `HydroTimelineProvider` (recarga a medianoche), `HydroProgressWidget` y `@main HydroWidgetBundle`. |
| `HydroWidget/HydroWidgetView.swift` | 146 | Vistas `.systemSmall` y `.systemMedium` usando `HydroWidgetEntryView`. |
| `HydroWidget/WaterGlassView.swift` | 235 | Vaso vectorial animado con formas personalizadas (`TaperedGlassShape`, `WaterWaveFillShape`, burbujas). |

### 2.4 Suite de pruebas (`HydroTests/`) y documentación
- **Pruebas unitarias (`40` tests en `8` suites Swift Testing):** `WaterLogModelTests.swift` (5), `HydrationCalculationTests.swift` (5), `SwiftDataCRUDTests.swift` (5), `DateGroupingTests.swift` (3), `LocalizationTests.swift` (6), `HydroWidgetDataTests.swift` (5), `ReminderSchedulerTests.swift` (5), `WatchSyncPayloadTests.swift` (6).
- **Documentación existente:** `README.md` (216 líneas), `CHANGELOG.md` (102 líneas), `docs/ARCHITECTURE.md` (294 líneas).

---

## 3. Modelos de datos

### 3.1 Entidad SwiftData (`Hydro/Models/WaterLog.swift`)
```swift
@Model
final class WaterLog: Identifiable {
    var id: UUID
    var timestamp: Date
    var amountMl: Double
    var containerType: String
}
```
- **Relaciones:** Ninguna (modelo plano único en el esquema `ModelContainer(for: WaterLog.self)`).
- **Integridad:** `id` es `UUID`, pero **no** tiene `@Attribute(.unique)`. La unicidad se gestiona en memoria dentro de `WatchSyncMerger`.
- **Valores permitidos:** `containerType` almacena el `rawValue` en inglés de `ContainerPreset` (`"Glass"`, `"Bottle"`, `"Flask"`, `"Mug"`, `"Tumbler"`, `"Custom"`) para garantizar portabilidad entre idiomas.
- **Ausencia de versionado:** No existe `VersionedSchema` ni `SchemaMigrationPlan`.

### 3.2 Tipos auxiliares y DTOs
- `ContainerPreset` (`enum String, CaseIterable, Identifiable` en `WaterLog.swift`): 6 presets estáticos con `defaultAmountMl` (250, 500, 750, 350, 400, 250), icono SF Symbol y `localizedName(locale:)`. No es persistente ni editable por el usuario.
- `WatchWaterLogDTO` y `WatchSyncPayload` (`Hydro/Sync/WatchSyncPayload.swift`): DTOs `Codable`/`Sendable` serializados con `JSONEncoder` (`.iso8601`) bajo la clave `"hydroSyncPayload"`.
- `HydroWidgetSnapshot` (`Hydro/WidgetShared/HydroWidgetData.swift`): Instantánea `Codable` con `todayTotalMl`, `dailyGoalMl` y `updatedAt`, con reseteo automático si `updatedAt` no corresponde al día actual.
- `HistoryView.DayIntake` (`Hydro/Views/HistoryView.swift`): Modelo local transitorio para Swift Charts.

### 3.3 Configuración de targets y entitlements relevantes para datos
- **Almacenamiento SwiftData aislado:** Tanto `Hydro` como `HydroWatch` inicializan `try! ModelContainer(for: WaterLog.self)` por defecto, generando almacenes SQLite locales independientes en cada dispositivo (sincronizados por `WatchConnectivity`).
- **App Group compartido (`group.com.ferrandini.hydro.app`):** Declarado en `Hydro/Hydro.entitlements` y `HydroWidget/HydroWidget.entitlements`. Solo se usa para `HydroWidgetStore` (`UserDefaults`), **no** para SwiftData ni para preferencias generales (`dailyGoalMl` sigue en `UserDefaults.standard`).

---

## 4. Funcionalidades existentes

| Área | Funcionalidades implementadas actualmente |
| :--- | :--- |
| **Registro de ingesta (iOS)** | Anillo de progreso (`ProgressRingView`), botones rápidos (`+250 ml` Vaso, `+500 ml` Botella, `+750 ml` Termo), hoja personalizada (`CustomIntakeSheet`: slider 50–2000 ml, deltas -100/-50/+50/+100/+250 hasta 3000 ml, 6 presets, `DatePicker` retroactivo), banner de celebración al cumplir meta, lista de registros de hoy con botón de papelera (nota: sin gesto `.onDelete` nativo en iOS porque usa `ScrollView` + `VStack`, sí tiene botón trash por fila). |
| **Historial y analíticas (iOS)** | Gráfico Swift Charts de los últimos 7 días (`BarMark` + `RuleMark` de meta), métricas semanales (`7-Day Avg`, `Goal Hit`, `Peak Day`), tarjetas agrupadas por día (`Today`, `Yesterday`, fecha) con borrado individual por fila. |
| **Ajustes (iOS)** | Meta diaria (`500–5000 ml` vía `Slider`, `Stepper` y chips `1500/2000/2500/3000`), recordatorios horarios configurables (`08:00–22:00` por defecto, soporte nocturno), guía de medidas estándar, borrado total de datos con alerta de confirmación, sección Acerca de. |
| **WidgetKit (`HydroWidget`)** | Widget `.systemSmall` y `.systemMedium` con gráfico vectorial `WaterGlassView`, porcentaje, meta diaria y actualización programada a medianoche. |
| **Apple Watch (`HydroWatch`)** | Navegación vertical por páginas (`WatchContentView`, `WatchLogsView`, `WatchSettingsView`), entrada personalizada con Digital Crown (`WatchCustomIntakeView`), borrado con `.onDelete`, estado de sincronización con iPhone. |
| **Sincronización (`WatchConnectivity`)** | Envío en tiempo real (`sendMessage`), diferido (`transferUserInfo`) y snapshot (`updateApplicationContext`) para altas, borrados individuales, borrado total y meta diaria (resolución por timestamp). |
| **Localización (`en` / `es`)** | 113 claves en `Localizable.xcstrings` con pluralización (`%lld entries` / `%lld reminders`) y resolución dual `Bundle.module` / `Bundle.main`. |
| **Pruebas unitarias** | 40 tests en 8 suites sobre modelos, cálculos, CRUD en memoria, agrupación por fecha, localización, snapshots de widget, planificación de recordatorios y merge/tombstones de Watch. |

---

## 5. Funcionalidades pendientes (vs. visión Hydro 2.0)

Comparativa directa frente a los pilares funcionales planeados para **Hydro 2.0**:

| Pilar Hydro 2.0 | Estado actual | Brecha técnica para Hydro 2.0 |
| :--- | :---: | :--- |
| **Gestión avanzada de registros** (edición de registros existentes, notas, tipo de bebida, swipe-to-delete iOS, deshacer) | ❌ Pendiente | Solo existe inserción y borrado definitivo; `ContentView` usa `VStack` sin swipe-to-delete ni edición de entradas pasadas. |
| **Recipientes personalizados** (crear, editar, reordenar, iconos/colores propios) | ❌ Pendiente | `ContainerPreset` es un `enum` estático de 6 casos; no existe entidad SwiftData ni UI de administración. |
| **Motor inteligente de hidratación** (factores de hidratación por bebida: café, té, isotónica; peso/clima/actividad) | ❌ Pendiente | Toda entrada suma 1:1 en `amountMl` sin factor de hidratación ni perfil fisiológico. |
| **Aprendizaje de hábitos y predicción de objetivos** (detección de franjas habituales, ritmo esperado, objetivo dinámico) | ❌ Pendiente | `dailyGoalMl` es un valor estático en `@AppStorage` sin análisis histórico ni predicción. |
| **Recordatorios adaptativos** (silencio automático al cumplir meta, ajuste según ritmo real, acciones rápidas en notificación) | ⚠️ Parcial | `ReminderScheduler` solo programa alarmas fijas por hora (`:00`) sin considerar ingesta actual ni categorías de notificación accionables. |
| **Estadísticas avanzadas** (rachas/streaks, vistas 30 días / mes / año, distribución por recipiente, exportación CSV/JSON) | ⚠️ Parcial | `HistoryView` solo calcula KPIs de los últimos 7 días y lista plana completa. |
| **Widgets interactivos** (botones `+250 ml` desde Home/Lock Screen con App Intents, accesorios Lock Screen `.accessoryCircular`) | ⚠️ Parcial | `HydroWidget` usa `StaticConfiguration` solo de lectura (`.systemSmall`/`.systemMedium`); no usa `AppIntentConfiguration` ni familias Lock Screen. |
| **Siri & App Intents** ("Registrar agua con Siri", Atajos, Spotlight) | ❌ Pendiente | No hay ningún `AppIntent` ni `AppShortcutsProvider`. |
| **Apple Watch avanzado** (complicaciones WidgetKit/Smart Stack, edición/estadísticas en Watch) | ⚠️ Parcial | Existe `HydroWatch` completo para registro/lista/ajustes, pero sin target de complicaciones (`WidgetKit` watchOS) ni historial semanal en Watch. |
| **Integración Apple Health / HealthKit** (lectura/escritura `HKQuantityTypeIdentifier.dietaryWater`, sincronización bidireccional) | ❌ Pendiente | Sin `HealthKit` entitlement, sin claves `NSHealth*UsageDescription` en `Info.plist` y sin servicio de importación/exportación HealthKit. |

---

## 6. Componentes reutilizables

### Listos para reutilizar o extender en Hydro 2.0
1. **`Hydro/Localization.swift` (`HydroBundle`, `L10n`):** Abstracción limpia para localizar strings estáticos/dinámicos entre Xcode y SwiftPM. Extensible a nuevos targets (`HydroIntents`, `HydroWatchWidgets`).
2. **`Hydro/Models/WaterLog.swift` (`WaterLog` + `ContainerPreset`):** Proporciona `formattedAmount`, `containerIcon`, `localizedContainerName(locale:)`, `totalIntakeToday(in:)`.
3. **`Hydro/Sync/WatchSyncPayload.swift` (`WatchSyncMerger`):** Motor puro, determinista y `Sendable`, completamente desacoplado de `WCSession` y SwiftUI, ideal como base de un módulo compartido de dominio/sincronización.
4. **`Hydro/WidgetShared/HydroWidgetData.swift` (`HydroWidgetSnapshot`, `HydroWidgetStore`):** Puente App Group limpio y probado con reseteo de medianoche.
5. **`Hydro/Components/ProgressRingView.swift`:** Componente parametrizable (`ringSize`, `lineWidth`, `currentMl`, `targetMl`).
6. **`Hydro/Components/QuickAddButton.swift` (`QuickAddButton`, `BouncyButtonStyle`):** Botón táctil accesible y reutilizable para presets rápidos o recipientes personalizados.
7. **`HydroWidget/WaterGlassView.swift`:** Gráfico vectorial puro (`Shape`/`InsettableShape`) reutilizable en vistas de detalle, onboarding o complicaciones.
8. **`Hydro/ReminderScheduler.swift`:** Base sólida para cálculo de ventanas horarias (`scheduledHours`, `clampHour`, `formattedHour`), extensible hacia programación adaptativa.

---

## 7. Riesgos de migración

1. **Ausencia de `VersionedSchema` y `SchemaMigrationPlan`:**  
   `WaterLog` está definido directamente sin `SchemaV1`. Al introducir nuevas propiedades en `WaterLog` (p. ej. `beverageType`, `hydrationFactor`, `notes`, `updatedAt`, `isDeleted`) o nuevas entidades (`CustomContainer`, `HydrationProfile`, `HabitSnapshot`) en Hydro 2.0, un cambio no versionado o con restricciones nuevas (`@Attribute(.unique)`) puede provocar fallo de apertura del `ModelContainer`.
2. **Inicialización fatal con `try! ModelContainer(...)`:**  
   Tanto `HydroApp.swift:11` como `HydroWatchApp.swift:10` usan `try!`. Cualquier fallo de migración ligera/pesada en dispositivos de usuarios reales causará un crash inmediato en el arranque sin fallback ni diagnóstico.
3. **Ubicación por defecto del almacén SwiftData vs App Intents / Widgets:**  
   Actualmente `ModelContainer(for: WaterLog.self)` guarda la base de datos dentro del contenedor privado de la app (`Application Support`), inaccesible desde `HydroWidget` (necesario para widgets interactivos con App Intents o si la extensión consulta logs directamente). Mover la base SQLite al App Group (`group.com.ferrandini.hydro.app`) requerirá **migración física segura del archivo `.store`** desde el contenedor antiguo al compartido para no perder el historial de usuarios de v1.x.
4. **Inconsistencia de versiones (`1.0` vs `1.2.0`):**  
   `Info.plist` y `project.pbxproj` conservan `MARKETING_VERSION = 1.0` / `CFBundleShortVersionString = 1.0`, mientras `CHANGELOG.md` registra `1.2.0`. Antes de Hydro 2.0 debe unificarse el esquema de versionado.
5. **Restricciones del `Bundle` en `HydroWidget` e Intents:**  
   `HydroWidget` no compila `Localization.swift` ni usa `L10n`. Si se introducen `AppIntents` compartidos entre app y widget, las cadenas deben usar `LocalizedStringResource` compatible con ambos procesos y `Localizable.xcstrings`.

---

## 8. Problemas detectados (deuda técnica, duplicaciones y bugs latentes)

### 8.1 Bugs y brechas funcionales reales en el código actual
1. **Desincronización de `HydroWidget` al borrar desde `HistoryView` (`Hydro/Views/HistoryView.swift:394-400`):**  
   `HistoryView.deleteLog(_:)` elimina el registro de SwiftData y llama a `WatchSyncManager.shared.syncDeletedLog(id:)`, pero **no** actualiza `HydroWidgetStore.saveSnapshot(...)` ni llama a `HydroWidgetStore.reloadWidgets()`. Si el usuario borra un registro de hoy desde la pestaña Historial, el widget queda desactualizado hasta que `ContentView` vuelva a aparecer.
2. **Pérdida potencial de tombstones en `WatchSyncManager` (`Hydro/Sync/WatchSyncManager.swift:21, 192-195`):**  
   `saveTombstones(_ ids: Set<UUID>)` hace `Array(ids).suffix(Self.maxStoredTombstones)`. Al convertir un `Set<UUID>` sin orden determinista ni marca temporal y tomar `.suffix(500)`, al superar 500 eliminaciones se pueden descartar tombstones recientes arbitrariamente, permitiendo que un snapshot antiguo del Watch/iPhone resucite registros borrados.
3. **Resolución de meta diaria cuando `currentGoalUpdatedAt == nil` (`Hydro/Sync/WatchSyncPayload.swift:147-151`):**  
   En `WatchSyncMerger.merge(...)`, cuando `currentGoalUpdatedAt == nil`, la expresión `abs(incomingGoal - currentGoalMl) > 0.001 || currentGoalUpdatedAt == nil` evalúa siempre a `true`, sobrescribiendo innecesariamente el timestamp aunque el valor de la meta sea idéntico.
4. **Rango inconsistente en `CustomIntakeSheet` (`Hydro/Components/CustomIntakeSheet.swift:49` vs `167`):**  
   El `Slider` limita el volumen a `50...2000` ml, mientras `adjustAmount(by:)` permite subir hasta `3000.0` ml. Al superar `2000` ml mediante el botón `+250`, el `Slider` recibe un valor fuera de su rango declarado (`50...2000`).
5. **Versión hardcoded en Ajustes (`Hydro/Views/SettingsView.swift:219`):**  
   Muestra literalmente `L10n.string("1.0.0 (Build 1)")` en lugar de leer `CFBundleShortVersionString` y `CFBundleVersion` de `Bundle.main`.
6. **Consulta `@Query` sin acotación temporal en `ContentView`, `HistoryView`, `WatchContentView` y `WatchLogsView`:**  
   Todas las vistas cargan la colección completa `allLogs` en memoria sin predicado ni ventana de fechas. Con años de historial en Hydro 2.0, `ContentView` y `WatchContentView` filtrarán miles de registros en cada render.

### 8.2 Duplicación de lógica entre iOS, Watch y Widget
- **Cálculo de ingesta de hoy:** Aunque `WaterLog.totalIntakeToday(in:)` existe en `WaterLog.swift`, `ContentView.swift` (`18-25`), `WatchContentView.swift` (`15-22`) y `WatchLogsView.swift` (`11-18`) duplican el filtrado `isDateInToday` y `.reduce(0.0)`.
- **Cálculo de porcentaje, progreso y meta cumplida:** Repetido de forma independiente en `ProgressRingView.swift`, `WatchContentView.swift`, `ContentView.swift` (`isGoalMet`) y `HydroWidgetData.swift` (`HydroWidgetSnapshot`).
- **Actualización de snapshot para WidgetKit:** Repetida en `ContentView.swift:349-352`, `SettingsView.swift:327-331` y `WatchSyncManager.swift:163-168`.
- **Colores de marca hardcoded en SwiftUI:** `HydroCyan`, `HydroBlue`, `HydroTeal` y `HydroSuccess` existen como `.colorset` en `Hydro/Assets.xcassets/`, pero `ProgressRingView.swift` (lines 106-108) y `WatchContentView.swift` (lines 46-48) reconstruyen los valores `Color(red:green:blue:)` manualmente en código en lugar de usar los assets o una paleta compartida.
- **Formateo de volumen:** `WaterLog.formattedAmount` usa `String(format: "%.0f L", ...)` sin pasar por `L10n` ni formato localizado por `Locale` (separador decimal `,` vs `.`).

### 8.3 Consistencia de configuración y pruebas
- **Bundle ID inconsistente en tests:** `HydroTests` usa `com.hydro.app.tests` en `project.pbxproj`, mientras la app/extensiones usan `com.ferrandini.hydro.app*`.
- **Cobertura nula en capa UI, `WatchSyncManager` (integración `ModelContainer`) y targets Watch/Widget:** `Package.swift` solo compila la librería iOS/macOS; `HydroWatch` y `HydroWidget` no ejecutan tests automatizados en `swift test`.
- **Pequeño detalle de formato:** `Hydro/HydroApp.swift:1` tiene 4 espacios antes de `import SwiftUI`.

---

## 9. Recomendaciones arquitectónicas

Para escalar hacia **Hydro 2.0** sin romper la simplicidad del modelo MV ni la compatibilidad entre iOS, watchOS, WidgetKit y App Intents, se recomienda evolucionar hacia una arquitectura **MV Modular con Servicios de Dominio Compartidos**:

1. **Extraer un paquete/módulo local `HydroCore` (Swift Package compartido entre `Hydro`, `HydroWatch`, `HydroWidget` y `HydroIntents`):**
   - Mover modelos (`WaterLog`, futuros `CustomContainer`, `HydrationProfile`), `HydrationCalculator` (cálculo único de progreso, rachas, medias, factor de hidratación), `DateWindowAggregator` (ventanas 7d/30d/año), `HydroWidgetStore`, `WatchSyncPayload`/`WatchSyncMerger`, `Localization` y tokens de color (`HydroTheme`).
   - Eliminar toda duplicación de cálculo y permitir pruebas unitarias sobre **toda** la lógica de negocio con `swift test` y `xcodebuild`.
2. **Centralizar las operaciones de escritura en un servicio `HydrationStore` (`@MainActor`):**
   - Encapsular `logIntake(...)`, `updateLog(...)`, `deleteLog(...)`, `clearAllLogs(...)`, `updateDailyGoal(...)` en un único punto de entrada que garantice atómicamente: (a) persistencia en `ModelContext`, (b) actualización de `HydroWidgetStore` + `reloadWidgets()`, (c) emisión a `WatchSyncManager`, (d) recalibración de recordatorios adaptativos y (e) futura exportación a `HealthKit`.
   - Así se eliminan errores como el olvido del refresco de widget en `HistoryView.deleteLog`.
3. **Adoptar SwiftData `VersionedSchema` (`SchemaV1` → `SchemaV2`) y almacén App Group:**
   - Definir `HydroSchemaV1` con el `WaterLog` actual antes de añadir nuevos campos (`hydrationFactor`, `containerID`, `note`, `updatedAt`) o modelos (`CustomContainer`).
   - Migrar la ubicación del `ModelConfiguration` al App Group `group.com.ferrandini.hydro.app` con migración segura del `.store` previo y manejo de errores sin `try!` fatal, habilitando acceso directo desde **Widgets Interactivos** y **Siri/App Intents**.
4. **Endurecer el protocolo `WatchConnectivity`:**
   - Sustituir `Set<UUID>` sin orden en tombstones por un diccionario `[UUID: Date]` (tombstones con fecha de borrado y poda por antigüedad determinista o ventana de retención de 90 días).
   - Añadir versionado de esquema de payload (`schemaVersion: Int`) para interoperabilidad segura durante actualizaciones entre iPhone y Watch.
5. **Optimizar consultas SwiftData:**
   - Usar `#Predicate` con límites de fecha en `ContentView`, `WatchContentView`, `WatchLogsView` y `HistoryView` (p. ej. cargar solo hoy en las vistas de dashboard y ventanas paginadas en historial).

---

## 10. Plan de implementación priorizado (Hydro 2.0)

### Fase 1 — Consolidación del Núcleo y Deuda Técnica (Base obligatoria)
- Definir `HydroSchemaV1` (`VersionedSchema`) y manejo seguro de `ModelContainer` (sin `try!`) + migración opcional hacia contenedor App Group.
- Crear `HydrationStore` / `HydrationCalculator` compartidos para eliminar duplicación entre `ContentView`, `HistoryView`, `WatchContentView`, `WatchLogsView` y `HydroWidget`.
- Corregir bugs detectados: recarga de widget en `HistoryView.deleteLog`, rango `Slider` en `CustomIntakeSheet`, versión dinámica en `SettingsView`, tombstones con timestamp en `WatchSyncManager` y regla `currentGoalUpdatedAt == nil` en `WatchSyncMerger`.
- Acotar `@Query` con predicados temporales y unificar `BundleIdentifier` de `HydroTests`.

### Fase 2 — Gestión Avanzada de Registros, Recipientes y Bebidas
- Introducir entidad SwiftData `CustomContainer` (nombre, volumen, icono SF Symbol, color, orden) + migración `SchemaV2`.
- Permitir edición de registros existentes (`EditIntakeSheet`), notas opcionales, tipo de bebida con factor de hidratación (`hydrationFactor`) y swipe-to-delete nativo (`List` o gesto en `ContentView`).

### Fase 3 — Widgets Interactivos, Siri y App Intents
- Implementar `AppIntents` compartidos (`LogWaterIntent`, `QuickAddContainerIntent`, `GetHydrationProgressIntent`) usando `HydrationStore` sobre App Group.
- Migrar `HydroWidget` a `AppIntentConfiguration` con botones interactivos `+250 ml` / `+500 ml` y familias Lock Screen (`.accessoryCircular`, `.accessoryRectangular`).
- Exponer `AppShortcutsProvider` para Siri ("Registra un vaso de agua en Hydro").

### Fase 4 — Motor Inteligente de Hidratación y Recordatorios Adaptativos
- Implementar motor de cálculo de objetivo sugerido (perfil opcional, clima/actividad), aprendizaje de hábitos (franjas horarias frecuentes y proyección de fin de día).
- Evolucionar `ReminderScheduler` a **recordatorios adaptativos**: omitir o posponer notificaciones si el usuario ya cumplió su meta o registró agua recientemente, y añadir acciones rápidas en notificaciones (`+250 ml`, `Posponer 1h`).

### Fase 5 — Estadísticas Avanzadas y Apple Health (HealthKit)
- Ampliar `HistoryView` con vistas de 7 días / 30 días / año, rachas (`streaks`), desglose por tipo de bebida/recipiente y exportación CSV/JSON.
- Integrar **HealthKit** (`HKQuantityTypeIdentifier.dietaryWater`) con permisos en `Info.plist`, entitlement de HealthKit, sincronización bidireccional y deduplicación por `HKMetadataKeySyncIdentifier`.

### Fase 6 — Apple Watch 2.0 (Complicaciones y Smart Stack)
- Añadir extensión **WidgetKit para watchOS** con complicaciones circulares/rectangulares y tarjeta de Smart Stack sincronizadas con `HydroWatch`.
- Soportar recipientes personalizados y resumen semanal ligero en `HydroWatch`.
