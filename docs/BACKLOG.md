# Backlog Priorizado Post-2.0 — Hydro

**Fecha:** 2026-12-30  
**Línea base:** Hydro `1.7.1` (Build 9) — Fases 0–7 + P1–P5 (`123/123` tests en `21` suites; targets `Hydro`, `HydroWatch`, `HydroWidget`, `HydroWatchWidget`, `HydroTests`)  
**Documento relacionado:** [PROJECT_STATUS.md](../PROJECT_STATUS.md) · [ARCHITECTURE.md](ARCHITECTURE.md)

---

## Resumen Ejecutivo de Priorización

| Prioridad | Iniciativa | Targets / Módulos principales | Dependencias clave |
| :---: | :--- | :--- | :--- |
| **P1** | Complicaciones y Smart Stack en Apple Watch *(🟢 Completado)* | `HydroWatchWidget`, `HydroWatch`, `HydroWidgetData.swift`, `HydroWatchIntents.swift`, `Hydro.xcodeproj` | watchOS 10+, `WidgetKit`, `AppIntents`, App Group `group.com.ferrandini.hydro.app` |
| **P2** | Sincronización de recipientes personalizados iPhone ↔ Apple Watch *(🟢 Completado)* | `CustomContainer.swift`, `WatchSyncPayload.swift`, `WatchSyncManager.swift`, `HydrationService.swift`, `WatchContentView.swift`, `WatchSettingsView.swift` | Extensión retrocompatible `WatchCustomContainerDTO` + `PendingSyncOperation.containerCatalog` sobre `WCSession` (`HydroSchemaV2` sin cambios) |
| **P3** | Meta diaria adaptativa por entrenamiento y clima *(🟢 Completado)* | `AdaptiveGoalEngine.swift`, `WeatherContextService.swift`, `AdaptiveGoalCoordinator.swift`, `HealthKitService.swift`, `AdaptiveGoalSettingsView.swift`, `HydrationInsightCard.swift` | HealthKit (`HKWorkout`), `WeatherKit` + `CoreLocation` (`kCLLocationAccuracyKilometer`, opt-in estricto), entitlements `com.apple.developer.weatherkit` |
| **P4** | Exportación de datos (CSV / JSON) y copia/sincronización en iCloud (CloudKit) *(🟢 Completado)* | `DataExportService.swift`, `CloudKitSyncService.swift`, `DataBackupView.swift`, `HydroSchema.swift`, `WaterLog.swift`, `CustomContainer.swift`, `Hydro.entitlements` | `CloudKit` (`iCloud.com.ferrandini.hydro.app`, opt-in con fallback local), `UniformTypeIdentifiers` (`.fileExporter` / `ShareLink` / `.fileImporter`) |
| **P5** | Soporte dual de unidades (`ml` / `L` / `fl oz`) y modo StandBy *(🟢 Completado)* | `HydrationVolumeFormatter.swift`, `HydroWidgetData.swift`, `WatchSyncPayload.swift`, `WatchSyncManager.swift`, `HydroAppIntents.swift`, `HydroWidgetView.swift`, `WaterGlassView.swift`, `HydroWatchWidgetView.swift`, vistas iOS/Watch | `HydroWidgetStore.sharedDefaults()` (`group.com.ferrandini.hydro.app`), `WatchConnectivity`, iOS 17+ `WidgetKit` StandBy |

---

## P1. Complicaciones y Smart Stack en Apple Watch

### Alcance
Crear una extensión dedicada de `WidgetKit` para watchOS (`HydroWatchWidget`, embebida en `HydroWatch`) que exponga el progreso de hidratación del día tanto en esferas del reloj como en el Smart Stack de watchOS 10+:
- **Familias de complicación y Smart Stack soportadas:**
  - `.accessoryCircular`: anillo de progreso compacto con porcentaje o ml actuales y meta diaria.
  - `.accessoryCorner`: progreso curvado en esquina con lectura breve (ej. `75%` o `1.5L`) y etiqueta del último registro o restante.
  - `.accessoryRectangular`: vista detallada para Smart Stack y complicaciones rectangulares mostrando progreso del día, restante (`remainingMl`), estado de ritmo (`paceStatus`) cuando esté disponible y acceso directo / botón interactivo de registro rápido (`+250 ml` / `Log250MlIntent` o deep link directo según capacidad de la familia en watchOS).
- **Lectura y refresco en Watch:** Reutilizar la estructura `HydroWidgetSnapshot` y la lógica pura de cálculo diario (`HydrationCalculator`) compartiendo un snapshot/almacén local en el Watch (con App Group propio de watchOS o `ModelContainer` compartido entre `HydroWatch` y `HydroWatchWidget`, dado que el App Group de iOS no comparte disco directamente entre iPhone y Apple Watch).

### Dependencias
- Nuevo target `HydroWatchWidget` en `Hydro.xcodeproj` (`watchOS 10.0+`) embebido en `HydroWatch`.
- Configuración de un App Group específico compartido entre la app `HydroWatch` y la extensión `HydroWatchWidget` (ej. `group.com.ferrandini.hydro.watch` o el mismo identificador en entitlements de ambos targets watchOS dentro del sandbox del reloj).
- Inclusión de `HydroWidgetData.swift`, `HydrationCalculator.swift`, `HydroAppIntents.swift` (adaptado a watchOS sin dependencias UIKit) y `Localizable.xcstrings` en el nuevo target.
- Dependencia funcional opcional con **P2** para mostrar en Smart Stack botones/etiquetas alineados con el catálogo sincronizado de `CustomContainer` (puede implementarse antes usando `+250 ml` / `+500 ml` fijos ya garantizados en `WatchContentView`).

### Consideraciones técnicas
- **Aislamiento iOS vs. watchOS:** Aunque `HydroWidget` en iOS lee `<AppGroup>/Library/Application Support/Hydro.store` (`group.com.ferrandini.hydro.app`), en Apple Watch `HydroWatch` mantiene su propio `ModelContainer` en watchOS y sincroniza vía `WatchConnectivity` (`WatchSyncManager`). Para evitar bloqueos SQLite entre `HydroWatch` y `HydroWatchWidget`, conviene persistir un `HydroWidgetSnapshot` ligero en `UserDefaults` del App Group watchOS tras cada mutación local o recepción `WatchSyncManager`, o bien compartir explícitamente el contenedor SwiftData watchOS vía `HydroModelContainerFactory`.
- **Presupuesto de recarga (`WidgetCenter`):** Reutilizar el throttling implementado en `HydroWidgetStore.reloadWidgets(force:)` (guardando el timestamp de última recarga) para no agotar el presupuesto diario de complicaciones en watchOS.
- **Guardas de compilación:** Seguir el patrón `#if os(watchOS)` / `#if HYDRO_WIDGET_EXTENSION` para no arrastrar `WatchConnectivity` ni `HealthKit` dentro de la extensión de complicaciones.
- **Medianoche y reinicio de día:** Aprovechar `effectiveTotalMl(referenceDate:)`, `effectiveRecentLogs(referenceDate:)` y programar entradas de timeline en `startOfDay` del día siguiente para limpiar la complicación automáticamente a las `00:00` sin esperar a abrir la app.

### Criterios de aceptación *(Completados en código y tests automatizados; pendiente validación visual en Watch físico)*
- [x] Nuevo target `HydroWatchWidget` compila limpio bajo `xcodebuild -scheme HydroWatch` y `-scheme HydroWatchWidget` (`watchOS Simulator`).
- [x] Las familias `.accessoryCircular`, `.accessoryCorner`, `.accessoryInline` y `.accessoryRectangular` renderizan mediante `HydroWatchTimelineProvider` / `HydroWatchWidgetView` con recarga vía `HydroWidgetStore.reloadWidgets` (`watchWidgetKind = "HydroWatchProgressWidget"`).
- [x] El widget en Smart Stack permite registrar una toma rápida fija `+250 ml` (`Button(intent: LogWatch250MlIntent())` vía `WatchWidgetExecutor.logQuick250Ml` con `IntakeSource.watchWidget`) y encola `PendingSyncOperation.upsert` en `WatchSyncPendingStore` para sincronización sin duplicados hacia iPhone.
- [x] Al cruzar la medianoche (`23:59 → 00:01`), el timeline programa entrada en `startOfDay` siguiente con política `.atEnd` y `effectiveTotalMl` / `effectiveRecentLogs` reinician a `0 ml` sin requerir apertura manual de `HydroWatch`.
- [x] Pruebas unitarias en `HydroTests/WatchWidgetAndComplicationsTests.swift` validan el flujo completo, el reseteo diario, la migración de `default.store` de Watch al App Group y las cadenas `en`/`es` en `Hydro/Localizable.xcstrings`.

---

## P2. Sincronización de recipientes personalizados iPhone ↔ Apple Watch

### Alcance
Cerrar la brecha actual entre iPhone y Apple Watch donde los registros `WaterLog` ya transportan `containerID`, `containerIconOverride` y `containerColorHex` vía `WatchWaterLogDTO`, pero los presets definidos por el usuario en `CustomContainer` (creados, editados, reordenados, desactivados o eliminados en `ContainersManagementView`) no se replican automáticamente a `HydroWatch`:
- Extender `WatchSyncPayload` y `PendingSyncOperation` para transportar instantáneas y/o operaciones del catálogo `CustomContainer` (incluyendo `id`, `name`, `amountMl`, `icon`, `colorHex`, `sortOrder`, `isActive`, `presetKey`, `updatedAt` y tombstones de eliminación).
- Aplicar la fusión determinista en `WatchSyncMerger` conservando la compatibilidad retroactiva con payloads existentes que no incluyan recipientes.
- Actualizar automáticamente los accesos rápidos en `WatchContentView` cuando cambien los recipientes activos desde iPhone (manteniendo las opciones de acceso rápido garantizadas `+250 ml` y `+500 ml` si no hubiera recipientes activos).

### Dependencias
- `Hydro/Models/CustomContainer.swift` (evaluar añadir `updatedAt: Date?` en `HydroSchemaV2` → `HydroSchemaV3` mediante `HydroMigrationPlan` ligero si se desea resolución LWW por recipiente, o usar `sentAt` / instantánea autoritativa con timestamp de catálogo en `WatchSyncPayload`).
- `Hydro/Sync/WatchSyncPayload.swift`, `Hydro/Sync/WatchSyncManager.swift`, `Hydro/Services/HydrationService.swift` y `HydroWatch/WatchContentView.swift`.
- `Hydro/Models/HydroSchema.swift`: si se modifica el modelo SwiftData `CustomContainer`, es obligatorio añadir `HydroSchemaV3` y nueva etapa en `HydroMigrationPlan` manteniendo la migración no destructiva e incorporación legacy intactas.

### Consideraciones técnicas
- **Compatibilidad retroactiva del payload:** Los nuevos campos en `WatchSyncPayload` (ej. `containers: [WatchCustomContainerDTO]?`, `deletedContainerIDs: [UUID]?`, `deletedContainerTimestamps: [UUID: Date]?`, `containersUpdatedAt: Date?`) deben ser opcionales en `Codable` para decodificar sin fallo mensajes antiguos en tránsito o colas `hydro.watchsync.pendingOps.v1` persistidas antes de actualizar.
- **Deduplicación de presets semilla (`presetKey`):** Al inicializar la app por primera vez en iPhone y Watch, `HydrationService.seedDefaultContainersIfNeeded()` genera UUIDs distintos para `Glass`, `Bottle`, `Flask` y `Mug` en cada dispositivo. `WatchSyncMerger` debe hacer match por `id` **o** por `presetKey` no nulo (como ya hace `mergeRecoveredData` en `HydroSchema.swift`) para no duplicar los 4 recipientes por defecto en `WatchContentView`.
- **Cola offline y coalescencia:** Extender `WatchSyncMerger.coalescingPendingOperations` para coalescer actualizaciones/borrados de recipientes por `containerID` cuando el Watch o el iPhone estén desconectados.
- **Límites de tamaño en `WCSession.updateApplicationContext`:** Mantener los DTOs de `CustomContainer` ligeros (solo metadatos, sin assets binarios) para respetar el límite de contexto de `WatchConnectivity`.

### Criterios de aceptación *(Completados en código y tests automatizados bajo modelo autoritativo iPhone → Watch; pendiente validación en Watch emparejado físico)*
- [x] Crear, editar, reordenar, activar/desactivar o eliminar un `CustomContainer` en iPhone dispara `WatchSyncManager.syncContainers(...)` (`WatchCustomContainerDTO` + `PendingSyncOperation.containerCatalog`) y actualiza `WatchContentView` (usando `+250 ml` / `+500 ml` solo como fallback cuando `activeContainers.isEmpty`) y `WatchSettingsView` (`Active Containers`).
- [x] Los 4 presets semilla (`presetKey`: `glass`, `bottle`, `flask`, `mug`) se deduplican por `UUID` o `presetKey` case-insensitive en `WatchSyncMerger.mergeContainers(...)`, sin duplicarse entre iPhone y Watch.
- [x] La instantánea autoritativa `iPhone → Watch` elimina recipientes borrados en iPhone, respeta monotonicidad por `containersUpdatedAt` (`hydro.watchsync.containersUpdatedAt.v1`), conserva los `WaterLog` históricos (`containerIconOverride` / `containerColorHex`) intactos y no requiere cambios en `HydroSchemaV2`.
- [x] `HydroTests/ContainerSyncTests.swift` cubre decodificación retrocompatible, coalescencia offline de `containerCatalog`, deduplicación por `presetKey`, ignorado de timestamps obsoletos, flujo extremo a extremo `HydrationService` → `WatchSyncManager` → Watch `ModelContext` y traducción `es` (`102/102` tests en `18` suites).

---

## P3. Meta diaria adaptativa por entrenamiento y clima

### Alcance
Calcular recomendaciones dinámicas y **opt-in** de ajuste sobre la meta diaria base (`dailyGoalMl`) a partir de dos señales contextuales opcionales:
1. **Entrenamientos y gasto activo (HealthKit `HKWorkout` / `activeEnergyBurned`):** Lectura opcional en primer plano/refresco de entrenamientos recientes del día para estimar reposición hídrica adicional según duración o intensidad.
2. **Clima / temperatura ambiente (`WeatherKit`):** Lectura opcional de temperatura máxima/actual y humedad exterior (mediante `WeatherService` + ubicación aproximada autorizada o ciudad/ubicación puntual) para sugerir un incremento moderado en días calurosos.
- **Experiencia de usuario transparente y no intrusiva:**
  - Mostrar la **meta base** vs. **ajuste sugerido** (`+X ml por entrenamiento` / `+Y ml por calor`) en `HydrationInsightCard` y `SettingsView`, permitiendo al usuario activar/desactivar cada fuente por separado y elegir entre **solo sugerir** o **aplicar automáticamente** dentro de límites seguros (`HydrationCalculator.minDailyGoalMl...maxDailyGoalMl`).

### Dependencias
- **Entrenamientos:** `HealthKitService.swift` (`HealthKitClientProtocol` extendido para consultar `HKWorkoutType.workoutType()`), `Hydro.entitlements` y autorización explícita de lectura adicional en `HealthKitSettingsView`.
- **Clima:** Nuevo capability `WeatherKit` en Apple Developer Portal y `Hydro.entitlements`, permiso opcional `NSLocationWhenInUseUsageDescription` en `Hydro/Info.plist` + `en.lproj/InfoPlist.strings` + `es.lproj/InfoPlist.strings`, y protocolo inyectable `WeatherClientProtocol` para pruebas deterministas sin red.
- **Motor puro:** Nuevo módulo en `Hydro/Intelligence/` (ej. `AdaptiveGoalEngine.swift`) integrado con `HydrationPaceEngine` / `GoalPredictionEngine` y `HydroWidgetSnapshot`.

### Consideraciones técnicas
- **Privacidad y flujo estricto opt-in:** Igual que `HealthKitService` (`isHealthKitEnabled = false` por defecto), ni HealthKit Workouts ni Location/WeatherKit pueden mostrar prompts del sistema en el arranque sin acción explícita del usuario en `SettingsView`.
- **Separación de meta base vs. meta efectiva del día:** No sobrescribir destructivamente `dailyGoalMl` (que representa la meta base del usuario y se sincroniza con Watch vía `WatchSyncManager`) cuando se aplique un ajuste temporal de hoy; persistir el ajuste diario calculado con fecha de expiración al final del día y sincronizar la meta efectiva hacia `HydroWidgetStore` / `WatchSyncManager` solo si el modo auto-aplicar está activo.
- **Límites fisiológicos y fallback offline:** Acotar el ajuste combinado (ej. tope máximo diario razonable y validación contra `HydrationCalculator.maxDailyGoalMl`) y degradar silenciosamente a la meta base sin errores visibles si no hay red, si el permiso fue denegado o en simulador/macOS donde `WeatherKit` no esté disponible.
- **Determinismo en pruebas y concurrencia Swift 6:** Toda la fórmula de cálculo debe residir en un motor puro `Sendable` sin depender de UI ni SDKs reales, testeable con clientes mock (`MockHealthKitClient`, `MockWeatherClient`).

### Criterios de aceptación *(Completados en código y tests automatizados; pendiente validación en hardware real para `HKWorkout` / `WeatherKit`)*
- [x] Activación independiente (ambas apagadas por defecto) para *Workouts (`HealthKit`)* y *Weather (`WeatherKit`)* en `AdaptiveGoalSettingsView` (bajo `Intelligence` en `SettingsView`), con estado claro de permisos (`Authorized` / `Denied` / `Not Requested` / `Unavailable`) y botón de autorización explícita.
- [x] Desglose explícito en `HydrationInsightCard` y `AdaptiveGoalSettingsView` entre `baseGoalMl`, suplemento (`workoutBonusMl` / `weatherBonusMl`) y `effectiveGoalMl`, con botones *Apply Today* / *Dismiss* o *Auto-Apply*, propagado vía `HydroWidgetStore.effectiveDailyGoalMl(...)` hacia `ContentView`, `HydroWidget`, Siri `AppIntents` y `ReminderNotificationManager`, con degradación limpia sin conexión o permiso denegado.
- [x] Cero prompts de HealthKit o Ubicación al iniciar la app si el usuario no ha activado o autorizado explícitamente las señales.
- [x] `HydroTests/AdaptiveGoalEngineTests.swift` cubre cálculo por duración/energía (~400 ml/h hasta 1.25x, redondeo a 50 ml), tramos térmicos + bono de humedad (+100 ml), tope `+1,000 ml` diario y `5,000 ml` global, reseteo a medianoche/DST, `Apply`/`Dismiss`/`Auto-Apply`, cero prompts/fallback offline con `MockHealthKitClient` + `MockWeatherClient`, y localización `en`/`es` (`442` claves; `109/109` tests en `19` suites).

---

## P4. Exportación de datos (CSV / JSON) y copia/sincronización en iCloud (CloudKit)

### Alcance
Ampliar la sección `Data Management` de `SettingsView` con capacidades portables de respaldo y continuidad multidispositivo:
1. **Exportación de datos (CSV / JSON):**
   - Generar archivos `.csv` (UTF-8 con cabecera RFC 4180, columnas `id,timestamp_iso8601,amount_ml,container_type,source,updated_at,container_id`) y `.json` (esquema versionado con metadatos de exportación, `dailyGoalMl`, `CustomContainer`s y array de `WaterLog`s) desde el almacén SwiftData completo.
   - Exponer exportación mediante `ShareLink` / `.fileExporter` desde `SettingsView` (`Data Management`), con opción de rango (`Todo el historial`, `Últimos 30 días`, `Últimos 12 meses`).
2. **Copia y sincronización en iCloud (CloudKit):**
   - Activar sincronización automática opcional vía SwiftData + `CloudKit` (`ModelConfiguration(..., cloudKitDatabase: .automatic)` o privado `iCloud.com.ferrandini.hydro.app`) entre dispositivos del mismo Apple ID (iPhone ↔ iPad ↔ futuros clientes), manteniendo el contenedor compartido App Group para `HydroWidget` y Siri Intents.

### Dependencias
- **Exportación:** `HydrationService.swift` / nuevo `DataExportService.swift` (puro en Swift/Foundation para correr en `swift test`), `SettingsView.swift` (`Data Management`).
- **CloudKit:** Entitlements `com.apple.developer.icloud-container-identifiers` y `com.apple.developer.icloud-services` (`CloudKit`) en `Hydro.entitlements` (y `aps-environment` / background remote notifications para sync silencioso), más contenedor CloudKit registrado en Apple Developer Portal.
- **Compatibilidad de esquema SwiftData + CloudKit:** Revisión obligatoria de `HydroSchemaV2` (`WaterLog` y `CustomContainer`) frente a las restricciones estrictas de CoreData/SwiftData CloudKit (`@Attribute(.unique)` prohibido, todos los atributos con valor por defecto u opcionales, sin relaciones obligatorias no opcionales).

### Consideraciones técnicas
- **Restricciones críticas de SwiftData + CloudKit:**
  - Verificar en `HydroSchemaV2` que todas las propiedades de `WaterLog` y `CustomContainer` tengan valores por defecto o sean opcionales y no existan restricciones `unique` incompatibles con CloudKit (actualmente la deduplicación por `UUID` se garantiza por código en `HydrationService` y `WatchSyncMerger`, lo cual es favorable para CloudKit).
  - Evaluar si conviene introducir un `HydroSchemaV3` limpio antes de habilitar el esquema en producción en CloudKit (ya que los esquemas subidos a CloudKit Production son solo aditivos y no permiten borrar campos ni cambiar tipos).
- **No regresión en App Group e incorporación legacy:** `HydroModelContainerFactory.makeSharedAppContainer` debe seguir ejecutando la migración/incorporación local (`default.store` → `Hydro.store`, `.v1backup`) antes o junto con la configuración CloudKit, evitando duplicar registros al sincronizarse la primera vez un dispositivo con historial previo.
- **Evitar bucles con HealthKit y WatchSync:** Las importaciones remotas recibidas desde CloudKit no deben re-disparar exportaciones duplicadas a HealthKit ni generar tormentas de notificaciones en `ReminderNotificationManager`.
- **Seguridad en exportación CSV:** Escapar correctamente comillas, comas, saltos de línea y prevenir CSV formula injection (`=`, `+`, `-`, `@` iniciales en nombres de `CustomContainer` personalizados) además de probar rendimiento con miles de registros fuera del hilo principal si es necesario.

### Criterios de aceptación *(Completados en código y tests automatizados; pendiente validación en dispositivo real con sesión iCloud activa)*
- [x] Exportación CSV y JSON funcional desde `DataBackupView` (enlazada en `SettingsView` -> `Integrations` y `Data Management`) con selector `ExportTimeRange` (`.allTime`, `.last30Days`, `.last12Months`), `.fileExporter` + `ShareLink`, más importación `.fileImporter` (`importJSONBackup`) con fusión idempotente libre de duplicados (`DataExportService`).
- [x] Todos los atributos no opcionales de `WaterLog` y `CustomContainer` disponen de valores por defecto y cero `@Attribute(.unique)`, manteniendo compatibilidad con `HydroSchemaV2`, `HydroWidget` y Siri `AppIntents` (`canAttemptCloudKitInCurrentProcess` fuerza `.none` en extensiones/watchOS).
- [x] `HydroModelContainerFactory` mantiene intactas la migración e incorporación legacy (`default.store` → `Hydro.store`, `.v1backup`) antes/junto con CloudKit y nunca pierde ni duplica registros.
- [x] Si CloudKit no puede inicializarse (sin sesión iCloud, sin provisioning o en simulador/tests), `makeAppContainer` degrada automáticamente a `cloudKitDatabase: .none` sobre el mismo `Hydro.store` (`didFallbackFromCloudKit`), y `CloudKitSyncService` gestiona opt-in (`hydro.icloud.syncEnabled.v1`), `accountState` y `requiresRestartToApply` (`HydroTests/DataExportAndCloudKitTests.swift`, `479` claves `en`/`es`, `115/115` tests en `20` suites).

---

## P5. Soporte dual de unidades (`ml` / `L` / `fl oz`) y modo StandBy

### Alcance
Adaptar la presentación y entrada de datos a preferencias métricas e imperiales, y optimizar los widgets iOS cuando se muestran en modo StandBy horizontal:
1. **Soporte dual de unidades (`ml` / `L` / `fl oz`):**
   - Nueva preferencia compartida en App Group (`HydroWidgetStore.sharedPreferenceKeys`, p. ej. `preferredVolumeUnit`: `.milliliters`, `.liters`, `.fluidOuncesUS` — o modo automático por `Locale` + selector manual en `SettingsView`).
   - Conversión centralizada exclusivamente en capa de formato y entrada (`HydrationVolumeFormatter` / `HydrationCalculator`): **el almacenamiento en SwiftData (`WaterLog.amountMl`, `CustomContainer.amountMl`), `WatchSyncPayload`, `HealthKitService` y las metas internas (`dailyGoalMl`) permanecen siempre en mililitros (`ml`)** para garantizar integridad histórica y compatibilidad entre versiones.
   - Soporte de `fl oz` en `ContentView`, `CustomIntakeSheet`, `HistoryView`, `SettingsView`, `ContainersManagementView`, `HydrationInsightCard`, `HydroWidget`, `HydroWatch` y respuestas habladas de Siri (`GetHydrationProgressIntent` / `GetRemainingWaterIntent`).
2. **Modo StandBy (iOS 17+):**
   - Refinamiento visual y tipográfico de `HydroWidgetView` (especialmente `.systemSmall` escalado a StandBy y `.accessoryRectangular`) respetando `@Environment(\.widgetRenderingMode)` (`.fullColor`, `.accented`, `.vibrant`) y `@Environment(\.showsWidgetContainerBackground)` para asegurar máximo contraste a distancia nocturna/en base de carga horizontal.

### Dependencias
- `Hydro/WidgetShared/HydroWidgetData.swift`: añadir nueva clave en `sharedPreferenceKeys` (aprovechando la migración por clave ya implementada en `migrateSharedPreferencesIfNeeded`) y opcionalmente reflejar `preferredUnit` o formatear en `HydroWidgetView` leyendo `HydroWidgetStore.sharedDefaults()`.
- `Hydro/Services/HydrationCalculator.swift` y `Hydro/Models/WaterLog.swift` (reemplazar formateos fijos `"ml"` / `"L"` por un formateador unificado sensible a unidad y `Locale`).
- `Hydro/Sync/WatchSyncPayload.swift` (evaluar propagar la preferencia de unidad al Apple Watch o leer `Locale` + ajuste en `WatchSettingsView`).
- `HydroWidget/HydroWidgetView.swift` y `Hydro/Localizable.xcstrings` (`fl oz`, abreviaturas y formatos localizados `en`/`es`).

### Consideraciones técnicas
- **Fuente única de verdad en `ml`:** Jamás convertir los campos persistidos `amountMl` o `dailyGoalMl` en `ModelContainer` al cambiar de unidad; cambiar entre `ml`, `L` y `fl oz` debe ser instantáneo, reversible y sin pérdida por redondeo acumulada (usar factor exacto US `1 fl oz = 29.5735295625 ml`, con pasos amigables en sliders/inputs como `0.5 fl oz` o `1 fl oz` y presets adaptados).
- **Consistencia entre targets:** Al residir la preferencia en `HydroWidgetStore.sharedDefaults()`, la app iOS, `HydroWidget` y `HydroAppIntents` reflejan el cambio de inmediato tras llamar a `HydroWidgetStore.reloadWidgets(force: true)`.
- **StandBy & Night Mode (`WidgetKit`):** En modo StandBy Night Mode (tinte rojo en iOS) o `.showsWidgetContainerBackground == false`, los gradientes de fondo oscuros pueden ocultarse automáticamente o renderizarse en modo `.vibrant`/`.accented`; ajustar grosores de trazo del anillo/vaso, jerarquía tipográfica (`fontDesign(.rounded)`), padding seguro y legibilidad de los números grandes sin recorte en `.systemSmall`.

### Criterios de aceptación *(Completados en código y tests automatizados; pendiente validación visual en dispositivo físico en modo StandBy / Night Mode)*
- [x] Selector de unidad (`Auto (System)`, `Metric (ml / L)`, `Milliliters (ml)`, `Fluid Ounces (fl oz)` vía `VolumeUnitPreference`) en `SettingsView` y `WatchSettingsView` persistido en App Group `UserDefaults` (`preferredVolumeUnit` + sync `WatchSyncPayload` con LWW) y reflejado en todas las vistas iOS/Watch, `HydroWidget`, `HydroWatchWidget` y diálogos de Siri (sin alterar `amountMl` en SwiftData ni `HKUnit.literUnit(with: .milli)` en `HealthKitService`).
- [x] Entrada personalizada (`CustomIntakeSheet`, `WatchCustomIntakeView`, `ContainersManagementView` y `LogCustomWaterIntent` con `VolumeInputUnitAppEnum`) acepta `ml` o `fl oz` (`2...100 fl oz` paso `0.5`, deltas `-4/-2/+2/+4/+8 fl oz`, metas `17...169 fl oz`) y valida equivalentes dentro de `1...5000 ml`.
- [x] `HydroWidgetView`, `WaterGlassView` y `HydroWatchWidgetView` adaptan trazos, `.widgetAccentable()`, `.monospacedDigit()` y contraste para `@Environment(\.widgetRenderingMode)` (`.fullColor`, `.accented`, `.vibrant`) y `@Environment(\.showsWidgetContainerBackground)` en StandBy y Night Mode sin recorte de cifras.
- [x] `HydroTests/UnitSupportTests.swift` cubre resolución `Auto (System)` (`en_US` vs `es_ES`), conversiones exactas `1 fl oz = 29.5735295625 ml`, invariancia histórica en `WaterLog`, límites/presets naturales en `fl oz`, sync `WatchSyncPayload`, Siri `LogCustomWaterIntent` en `fl oz` y localización `en`/`es` (`521` claves en `Localizable.xcstrings`, `123/123` tests en `21` suites).

---

## Criterios transversales de calidad (aplicables a P1–P5)

- **Sin regresiones en migración ni datos existentes:** Toda evolución de esquema (`HydroSchemaV3` o superior) debe integrarse en `HydroMigrationPlan` manteniendo la incorporación no destructiva de `HydroModelContainerFactory` y las pruebas de `HydroMigrationTests`.
- **Concurrencia estricta Swift 6:** Compilación limpia bajo `swift build -Xswiftc -strict-concurrency=complete` sin introducir warnings de aislamiento o data races.
- **Localización bilingüe completa:** Todas las nuevas cadenas visibles y frases de Siri/widgets deben añadirse en inglés y español en `Hydro/Localizable.xcstrings` (y `.strings` cuando aplique) y validarse con `xcrun xcstringstool compile --dry-run`.
- **Cobertura automatizada:** Cada iniciativa debe incorporar tests deterministas en `HydroTests/` ejecutables vía `swift test` (manteniendo el 100% de suite verde sobre la línea base actual `123/123`).
