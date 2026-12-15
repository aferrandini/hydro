import Foundation
import SwiftData
import SQLite3

/// Legacy v1.x SwiftData schema preserved verbatim for non-destructive V1 -> V2 store migration.
enum HydroSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version {
        Schema.Version(1, 0, 0)
    }

    static var models: [any PersistentModel.Type] {
        [WaterLog.self]
    }

    @Model
    final class WaterLog: Identifiable {
        var id: UUID
        var timestamp: Date
        var amountMl: Double
        var containerType: String

        init(
            id: UUID = UUID(),
            timestamp: Date = .now,
            amountMl: Double,
            containerType: String = "Glass"
        ) {
            self.id = id
            self.timestamp = timestamp
            self.amountMl = amountMl
            self.containerType = containerType
        }
    }
}

/// Hydro 2.0 Phase 1 schema introducing extended `WaterLog` metadata and `CustomContainer`.
enum HydroSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version {
        Schema.Version(2, 0, 0)
    }

    static var models: [any PersistentModel.Type] {
        [WaterLog.self, CustomContainer.self]
    }
}

/// Non-destructive migration plan from `HydroSchemaV1` to `HydroSchemaV2`.
enum HydroMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [HydroSchemaV1.self, HydroSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: HydroSchemaV1.self,
        toVersion: HydroSchemaV2.self
    )
}

/// Summary of records incorporated from a legacy store into Hydro 2.0.
struct LegacyIncorporationResult: Equatable, Sendable {
    let importedLogsCount: Int
    let importedContainersCount: Int
    let didMarkCompleted: Bool
}

/// Platform-independent snapshot of legacy rows recovered via SwiftData or read-only SQLite3.
private struct RecoveredLegacyStoreData {
    struct LogRow {
        let id: UUID
        let timestamp: Date
        let amountMl: Double
        let containerType: String
        let source: String
        let updatedAt: Date?
        let containerID: UUID?
        let containerIconOverride: String?
        let containerColorHex: String?
    }

    struct ContainerRow {
        let id: UUID
        let name: String
        let amountMl: Double
        let icon: String
        let colorHex: String
        let sortOrder: Int
        let isActive: Bool
        let presetKey: String?
    }

    let logs: [LogRow]
    let containers: [ContainerRow]
}

/// Safe `ModelContainer` builder avoiding fatal `try!` crashes on startup and non-destructively
/// incorporating legacy v1.x / unversioned SwiftData records on startup.
enum HydroModelContainerFactory {
    static let appGroupID = "group.com.ferrandini.hydro.app"
    static let cloudKitContainerIdentifier = "iCloud.com.ferrandini.hydro.app"
    private static let legacyMarkerPrefix = "hydro.legacyStore.incorporated.v2."

    /// Default non-App-Group SwiftData store path used by Hydro 1.x / early 2.0 installs.
    static func legacyDefaultStoreURL(fileManager: FileManager = .default) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("default.store")
    }

    /// Discovers candidate legacy `.store` locations across BOTH the App Group container
    /// (`<AppGroup>/Library/Application Support/default.store` + other non-Hydro `.store` files, prioritized first)
    /// and the private app sandbox (`Application Support/default.store`, `<BundleID>/default.store`, etc.).
    static func legacyCandidateStoreURLs(
        appGroupID: String = appGroupID,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        appGroupSupportDirectory: URL? = nil,
        sandboxSupportDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> [URL] {
        var candidates: [URL] = []

        // 1. App Group container Application Support (highest priority: Sun/Mon/Tue App-Group-era SwiftData store).
        let resolvedGroupSupport: URL?
        if let appGroupSupportDirectory {
            resolvedGroupSupport = appGroupSupportDirectory
        } else {
            resolvedGroupSupport = fileManager
                .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
        }
        if let resolvedGroupSupport {
            candidates.append(contentsOf: discoveredStoreURLs(in: resolvedGroupSupport, fileManager: fileManager))
        }

        // 2. Private Sandbox Application Support (+ optional <BundleID> subdirectory).
        let resolvedSandboxSupport = sandboxSupportDirectory
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        if let resolvedSandboxSupport {
            candidates.append(contentsOf: discoveredStoreURLs(in: resolvedSandboxSupport, fileManager: fileManager))
            if let bundleIdentifier, !bundleIdentifier.isEmpty {
                let bundleSubdir = resolvedSandboxSupport.appendingPathComponent(bundleIdentifier, isDirectory: true)
                candidates.append(contentsOf: discoveredStoreURLs(in: bundleSubdir, fileManager: fileManager))
            }
        }

        var seenPaths = Set<String>()
        return candidates.filter { url in
            let standardized = url.standardizedFileURL.path
            guard !seenPaths.contains(standardized) else { return false }
            seenPaths.insert(standardized)
            return true
        }
    }

    private static func discoveredStoreURLs(in directory: URL, fileManager: FileManager) -> [URL] {
        var urls: [URL] = [directory.appendingPathComponent("default.store")]
        if let contents = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            let extraStores = contents
                .filter { url in
                    let name = url.lastPathComponent
                    return url.pathExtension == "store"
                        && name != "Hydro.store"
                        && name != "default.store"
                        && !name.contains(".v1backup")
                }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            urls.append(contentsOf: extraStores)
        }
        return urls
    }

    /// Shared App Group SQLite store URL accessible to the main iOS app, WidgetKit extension, and App Intents.
    static func sharedStoreURL(
        appGroupID: String = appGroupID,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let groupRoot = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            return nil
        }
        let appSupportDir = groupRoot
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        try? fileManager.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        return appSupportDir.appendingPathComponent("Hydro.store")
    }

    /// Non-destructively copies a legacy SQLite store (and its `-wal`/`-shm` sidecars) into `destinationURL`
    /// when `destinationURL` does not yet exist. Returns `true` if a migration copy occurred.
    @discardableResult
    static func migrateLegacyStoreIfNeeded(
        from legacyURL: URL,
        to destinationURL: URL,
        fileManager: FileManager = .default
    ) throws -> Bool {
        guard !fileManager.fileExists(atPath: destinationURL.path),
              fileManager.fileExists(atPath: legacyURL.path) else {
            return false
        }

        let destinationDir = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)

        try copyStoreWithSidecars(from: legacyURL, to: destinationURL, fileManager: fileManager)
        return true
    }

    /// Incorporates any legacy `WaterLog` and `CustomContainer` records from `legacyURL` into `container`
    /// safely and idempotently (reading from a temp copy, deduplicating by `UUID`, and marking completion).
    @MainActor
    @discardableResult
    static func incorporateLegacyStoreIfNeeded(
        from legacyURL: URL,
        into container: ModelContainer,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) -> LegacyIncorporationResult {
        let markerKey = incorporationMarkerKey(for: legacyURL)
        guard !defaults.bool(forKey: markerKey) else {
            return LegacyIncorporationResult(importedLogsCount: 0, importedContainersCount: 0, didMarkCompleted: false)
        }
        guard fileManager.fileExists(atPath: legacyURL.path) else {
            return LegacyIncorporationResult(importedLogsCount: 0, importedContainersCount: 0, didMarkCompleted: false)
        }

        guard let recovered = readLegacyStoreDataSafely(from: legacyURL, fileManager: fileManager) else {
            return LegacyIncorporationResult(importedLogsCount: 0, importedContainersCount: 0, didMarkCompleted: false)
        }

        let counts = mergeRecoveredData(recovered, into: container.mainContext)
        defaults.set(true, forKey: markerKey)
        return LegacyIncorporationResult(
            importedLogsCount: counts.logs,
            importedContainersCount: counts.containers,
            didMarkCompleted: true
        )
    }

    /// Scans all discovered legacy candidate stores and incorporates their records into `container`.
    @MainActor
    @discardableResult
    static func incorporateAllLegacyStoresIfNeeded(
        into container: ModelContainer,
        excludingStoreURL: URL? = nil,
        appGroupID: String = appGroupID,
        legacyCandidates: [URL]? = nil,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) -> LegacyIncorporationResult {
        let candidates = legacyCandidates ?? legacyCandidateStoreURLs(appGroupID: appGroupID, fileManager: fileManager)
        let excludedPath = excludingStoreURL?.standardizedFileURL.path
        var totalLogs = 0
        var totalContainers = 0
        var markedAny = false

        for candidate in candidates {
            if let excludedPath, candidate.standardizedFileURL.path == excludedPath {
                continue
            }
            let result = incorporateLegacyStoreIfNeeded(
                from: candidate,
                into: container,
                defaults: defaults,
                fileManager: fileManager
            )
            totalLogs += result.importedLogsCount
            totalContainers += result.importedContainersCount
            if result.didMarkCompleted {
                markedAny = true
            }
        }

        return LegacyIncorporationResult(
            importedLogsCount: totalLogs,
            importedContainersCount: totalContainers,
            didMarkCompleted: markedAny
        )
    }

    private enum CloudKitAvailabilityError: Error {
        case unavailableInCurrentProcess
    }

    private static var canAttemptCloudKitInCurrentProcess: Bool {
        #if HYDRO_WIDGET_EXTENSION || os(watchOS) || SWIFT_PACKAGE
        return false
        #else
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            return false
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return false
        }
        return true
        #endif
    }

    /// Builds a migrated `ModelContainer` using `HydroMigrationPlan` and optional private CloudKit sync.
    static func makeContainer(
        url: URL? = nil,
        inMemory: Bool = false,
        cloudKitSyncEnabled: Bool = false
    ) throws -> ModelContainer {
        if inMemory && url == nil {
            let schema = Schema([WaterLog.self, CustomContainer.self])
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try ModelContainer(for: schema, configurations: [configuration])
        }

        if cloudKitSyncEnabled && !canAttemptCloudKitInCurrentProcess {
            throw CloudKitAvailabilityError.unavailableInCurrentProcess
        }

        let schema = Schema(versionedSchema: HydroSchemaV2.self)
        #if !HYDRO_WIDGET_EXTENSION && !os(watchOS)
        let resolvedCloudKit: ModelConfiguration.CloudKitDatabase = cloudKitSyncEnabled
            ? .private(cloudKitContainerIdentifier)
            : .none
        #else
        let resolvedCloudKit: ModelConfiguration.CloudKitDatabase = .none
        #endif

        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(
                schema: schema,
                url: url,
                cloudKitDatabase: resolvedCloudKit
            )
        } else {
            configuration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: resolvedCloudKit
            )
        }

        return try ModelContainer(
            for: schema,
            migrationPlan: HydroMigrationPlan.self,
            configurations: [configuration]
        )
    }

    /// Creates the app's persistent `ModelContainer`, migrating any pre-existing legacy store into the
    /// shared App Group container on iOS, incorporating stranded legacy rows if the App Group store already existed,
    /// falling back gracefully to local `.none` storage if CloudKit initialization fails,
    /// and recovering safely from unversioned legacy stores.
    @MainActor
    static func makeSharedAppContainer(
        appGroupID: String = appGroupID,
        customStoreURL: URL? = nil,
        legacyCandidates: [URL]? = nil,
        defaults: UserDefaults? = nil,
        cloudKitSyncEnabled: Bool = false,
        fileManager: FileManager = .default
    ) -> (container: ModelContainer, loadError: Error?, didFallbackFromCloudKit: Bool) {
        #if os(iOS) || os(watchOS)
        let targetURL = customStoreURL ?? sharedStoreURL(appGroupID: appGroupID, fileManager: fileManager)
        let candidates = legacyCandidates ?? legacyCandidateStoreURLs(appGroupID: appGroupID, fileManager: fileManager)
        let resolvedDefaults = defaults ?? (UserDefaults(suiteName: appGroupID) ?? .standard)

        if customStoreURL == nil, let targetURL {
            for candidate in candidates where candidate.standardizedFileURL.path != targetURL.standardizedFileURL.path {
                if (try? migrateLegacyStoreIfNeeded(from: candidate, to: targetURL, fileManager: fileManager)) == true {
                    break
                }
            }
        }

        let result = makeAppContainer(
            url: targetURL,
            cloudKitSyncEnabled: cloudKitSyncEnabled,
            fileManager: fileManager
        )
        if customStoreURL == nil {
            _ = incorporateAllLegacyStoresIfNeeded(
                into: result.container,
                excludingStoreURL: targetURL,
                appGroupID: appGroupID,
                legacyCandidates: candidates,
                defaults: resolvedDefaults,
                fileManager: fileManager
            )
        }
        return result
        #else
        return makeAppContainer(
            url: customStoreURL,
            cloudKitSyncEnabled: cloudKitSyncEnabled,
            fileManager: fileManager
        )
        #endif
    }

    /// Creates the app's persistent `ModelContainer`, falling back cleanly to local `.none` if CloudKit fails,
    /// recovering unversioned v1.x stores onto a clean V2 disk store without losing rows,
    /// and falling back to an in-memory store only as a last resort.
    @MainActor
    static func makeAppContainer(
        url: URL? = nil,
        cloudKitSyncEnabled: Bool = false,
        fileManager: FileManager = .default
    ) -> (container: ModelContainer, loadError: Error?, didFallbackFromCloudKit: Bool) {
        #if !HYDRO_WIDGET_EXTENSION && !os(watchOS)
        let requestedCloudKit = cloudKitSyncEnabled
        #else
        let requestedCloudKit = false
        #endif

        do {
            let container = try makeContainer(
                url: url,
                inMemory: false,
                cloudKitSyncEnabled: requestedCloudKit
            )
            return (container, nil, false)
        } catch {
            var didFallbackFromCloudKit = false
            #if !HYDRO_WIDGET_EXTENSION && !os(watchOS)
            if requestedCloudKit {
                didFallbackFromCloudKit = true
                if let localContainer = try? makeContainer(
                    url: url,
                    inMemory: false,
                    cloudKitSyncEnabled: false
                ) {
                    return (localContainer, nil, true)
                }
            }
            #endif

            // Scenario C: If an unversioned/incompatible store exists at `url`, recover its rows non-destructively.
            let diskURL = url ?? legacyDefaultStoreURL(fileManager: fileManager)
            if let diskURL, fileManager.fileExists(atPath: diskURL.path),
               let recovered = readLegacyStoreDataSafely(from: diskURL, fileManager: fileManager) {
                let backupURL = nextAvailableBackupURL(for: diskURL, fileManager: fileManager)
                do {
                    try moveStoreWithSidecars(from: diskURL, to: backupURL, fileManager: fileManager)
                    let freshContainer = try makeContainer(url: diskURL, inMemory: false, cloudKitSyncEnabled: false)
                    _ = mergeRecoveredData(recovered, into: freshContainer.mainContext)
                    return (freshContainer, nil, didFallbackFromCloudKit)
                } catch {
                    // Restore backup if creating a clean V2 store failed, before falling back to memory
                    if !fileManager.fileExists(atPath: diskURL.path),
                       fileManager.fileExists(atPath: backupURL.path) {
                        try? moveStoreWithSidecars(from: backupURL, to: diskURL, fileManager: fileManager)
                    }
                }
            }

            let fallbackSchema = Schema(versionedSchema: HydroSchemaV2.self)
            let fallbackConfig = ModelConfiguration(schema: fallbackSchema, isStoredInMemoryOnly: true)
            do {
                let fallback = try ModelContainer(for: fallbackSchema, configurations: [fallbackConfig])
                return (fallback, error, didFallbackFromCloudKit)
            } catch {
                preconditionFailure("Unable to initialize even an in-memory ModelContainer: \(error)")
            }
        }
    }

    // MARK: - Private Non-Destructive Recovery & SQLite3 Fallback

    private static func incorporationMarkerKey(for legacyURL: URL) -> String {
        let normalized = legacyURL.standardizedFileURL.path
        let safeToken = Data(normalized.utf8).base64EncodedString()
        return legacyMarkerPrefix + safeToken
    }

    private static func copyStoreWithSidecars(
        from sourceURL: URL,
        to destinationURL: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.copyItem(at: sourceURL, to: destinationURL)
        for suffix in ["-wal", "-shm"] {
            let sourceSidecar = URL(fileURLWithPath: sourceURL.path + suffix)
            let destSidecar = URL(fileURLWithPath: destinationURL.path + suffix)
            if fileManager.fileExists(atPath: sourceSidecar.path),
               !fileManager.fileExists(atPath: destSidecar.path) {
                try fileManager.copyItem(at: sourceSidecar, to: destSidecar)
            }
        }
    }

    private static func moveStoreWithSidecars(
        from sourceURL: URL,
        to destinationURL: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.moveItem(at: sourceURL, to: destinationURL)
        for suffix in ["-wal", "-shm"] {
            let sourceSidecar = URL(fileURLWithPath: sourceURL.path + suffix)
            let destSidecar = URL(fileURLWithPath: destinationURL.path + suffix)
            if fileManager.fileExists(atPath: sourceSidecar.path) {
                if fileManager.fileExists(atPath: destSidecar.path) {
                    try? fileManager.removeItem(at: destSidecar)
                }
                try fileManager.moveItem(at: sourceSidecar, to: destSidecar)
            }
        }
    }

    private static func nextAvailableBackupURL(for storeURL: URL, fileManager: FileManager) -> URL {
        let baseBackup = URL(fileURLWithPath: storeURL.path + ".v1backup")
        if !fileManager.fileExists(atPath: baseBackup.path) {
            return baseBackup
        }
        let timestamped = URL(fileURLWithPath: "\(storeURL.path).v1backup.\(Int(Date.now.timeIntervalSince1970))")
        if !fileManager.fileExists(atPath: timestamped.path) {
            return timestamped
        }
        return URL(fileURLWithPath: "\(storeURL.path).v1backup.\(UUID().uuidString)")
    }

    @MainActor
    private static func readLegacyStoreDataSafely(
        from sourceURL: URL,
        fileManager: FileManager
    ) -> RecoveredLegacyStoreData? {
        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("hydro-legacy-read-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        defer { try? fileManager.removeItem(at: tempDir) }

        let tempStoreURL = tempDir.appendingPathComponent("legacy.store")
        do {
            try copyStoreWithSidecars(from: sourceURL, to: tempStoreURL, fileManager: fileManager)
        } catch {
            return nil
        }

        // 1. Try opening temp copy through SwiftData (supports HydroSchemaV1 and HydroSchemaV2 stores).
        var swiftDataContainers: [RecoveredLegacyStoreData.ContainerRow] = []
        if let legacyContainer = try? makeContainer(url: tempStoreURL, inMemory: false) {
            let context = legacyContainer.mainContext
            let logs = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? []
            let containers = (try? context.fetch(FetchDescriptor<CustomContainer>())) ?? []
            let logRows = logs.map { log in
                RecoveredLegacyStoreData.LogRow(
                    id: log.id,
                    timestamp: log.timestamp,
                    amountMl: log.amountMl,
                    containerType: log.containerType,
                    source: log.source.isEmpty ? IntakeSource.iosApp.rawValue : log.source,
                    updatedAt: log.updatedAt,
                    containerID: log.containerID,
                    containerIconOverride: log.containerIconOverride,
                    containerColorHex: log.containerColorHex
                )
            }
            swiftDataContainers = containers.map { item in
                RecoveredLegacyStoreData.ContainerRow(
                    id: item.id,
                    name: item.name,
                    amountMl: item.amountMl,
                    icon: item.icon,
                    colorHex: item.colorHex,
                    sortOrder: item.sortOrder,
                    isActive: item.isActive,
                    presetKey: item.presetKey
                )
            }
            if !logRows.isEmpty {
                return RecoveredLegacyStoreData(logs: logRows, containers: swiftDataContainers)
            }
        }

        // 2. Fallback WAL-checkpointed SQLite3 reader on a fresh disposable temp copy so uncommitted `-wal` frames
        //    and unversioned v1.x stores (`ModelContainer(for: WaterLog.self)`) are never missed or masked.
        let sqliteTempURL = tempDir.appendingPathComponent("legacy_sqlite.store")
        guard (try? copyStoreWithSidecars(from: sourceURL, to: sqliteTempURL, fileManager: fileManager)) != nil else {
            return swiftDataContainers.isEmpty ? nil : RecoveredLegacyStoreData(logs: [], containers: swiftDataContainers)
        }
        if let sqliteRecovered = readLegacyRowsViaSQLite(at: sqliteTempURL) {
            let resolvedContainers = sqliteRecovered.containers.isEmpty ? swiftDataContainers : sqliteRecovered.containers
            return RecoveredLegacyStoreData(logs: sqliteRecovered.logs, containers: resolvedContainers)
        }
        return swiftDataContainers.isEmpty ? nil : RecoveredLegacyStoreData(logs: [], containers: swiftDataContainers)
    }

    @MainActor
    private static func mergeRecoveredData(
        _ recovered: RecoveredLegacyStoreData,
        into context: ModelContext
    ) -> (logs: Int, containers: Int) {
        let existingLogs = (try? context.fetch(FetchDescriptor<WaterLog>())) ?? []
        var existingLogIDs = Set(existingLogs.map(\.id))

        let existingContainers = (try? context.fetch(FetchDescriptor<CustomContainer>())) ?? []
        var existingContainerIDs = Set(existingContainers.map(\.id))
        var existingPresetKeys = Set(existingContainers.compactMap(\.presetKey))

        var insertedContainers = 0
        for row in recovered.containers {
            guard !existingContainerIDs.contains(row.id) else { continue }
            if let presetKey = row.presetKey, existingPresetKeys.contains(presetKey) {
                continue
            }
            let cleanName = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty,
                  row.amountMl.isFinite,
                  row.amountMl > 0,
                  row.amountMl <= HydrationCalculator.maxSingleIntakeMl else {
                continue
            }

            let container = CustomContainer(
                id: row.id,
                name: cleanName,
                amountMl: row.amountMl,
                icon: row.icon,
                colorHex: row.colorHex,
                sortOrder: row.sortOrder,
                isActive: row.isActive,
                presetKey: row.presetKey
            )
            context.insert(container)
            existingContainerIDs.insert(row.id)
            if let presetKey = row.presetKey {
                existingPresetKeys.insert(presetKey)
            }
            insertedContainers += 1
        }

        var insertedLogs = 0
        for row in recovered.logs {
            guard !existingLogIDs.contains(row.id),
                  row.amountMl.isFinite,
                  row.amountMl > 0,
                  row.amountMl <= HydrationCalculator.maxSingleIntakeMl else {
                continue
            }

            let log = WaterLog(
                id: row.id,
                timestamp: row.timestamp,
                amountMl: row.amountMl,
                containerType: row.containerType.isEmpty ? ContainerPreset.glass.rawValue : row.containerType,
                source: row.source.isEmpty ? IntakeSource.iosApp.rawValue : row.source,
                updatedAt: row.updatedAt,
                containerID: row.containerID,
                containerIconOverride: row.containerIconOverride,
                containerColorHex: row.containerColorHex
            )
            context.insert(log)
            existingLogIDs.insert(row.id)
            insertedLogs += 1
        }

        if insertedLogs > 0 || insertedContainers > 0 {
            try? context.save()
        }

        return (insertedLogs, insertedContainers)
    }

    private static func readLegacyRowsViaSQLite(at storeURL: URL) -> RecoveredLegacyStoreData? {
        var db: OpaquePointer?
        // Open the disposable temp copy read-write so `PRAGMA wal_checkpoint(TRUNCATE)` replays uncommitted `-wal` frames.
        if sqlite3_open_v2(storeURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let rwDB = db {
            sqlite3_exec(rwDB, "PRAGMA wal_checkpoint(TRUNCATE);", nil, nil, nil)
        } else {
            if let db { sqlite3_close(db) }
            db = nil
            guard sqlite3_open_v2(storeURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                if let db { sqlite3_close(db) }
                return nil
            }
        }
        guard let db else { return nil }
        defer { sqlite3_close(db) }

        let logColumns = tableColumns(named: "ZWATERLOG", in: db)
        guard logColumns.contains("ZAMOUNTML"), logColumns.contains("ZTIMESTAMP") else {
            return nil
        }

        var logRows: [RecoveredLegacyStoreData.LogRow] = []
        let selectableLogCols = [
            "ZID", "ZTIMESTAMP", "ZAMOUNTML", "ZCONTAINERTYPE",
            "ZSOURCE", "ZUPDATEDAT", "ZCONTAINERID", "ZCONTAINERICONOVERRIDE", "ZCONTAINERCOLORHEX"
        ].filter { logColumns.contains($0) }

        let logQuery = "SELECT \(selectableLogCols.joined(separator: ", ")) FROM ZWATERLOG;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, logQuery, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            let indexMap = Dictionary(uniqueKeysWithValues: selectableLogCols.enumerated().map { ($1, Int32($0)) })

            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let tsIdx = indexMap["ZTIMESTAMP"],
                      let amtIdx = indexMap["ZAMOUNTML"] else { continue }
                let amountMl = sqlite3_column_double(stmt, amtIdx)
                guard amountMl.isFinite, amountMl > 0 else { continue }

                let refInterval = sqlite3_column_double(stmt, tsIdx)
                let timestamp = Date(timeIntervalSinceReferenceDate: refInterval)
                let id = indexMap["ZID"].flatMap { readUUID(from: stmt, column: $0) } ?? UUID()
                let containerType = indexMap["ZCONTAINERTYPE"].flatMap { readString(from: stmt, column: $0) } ?? ContainerPreset.glass.rawValue
                let source = indexMap["ZSOURCE"].flatMap { readString(from: stmt, column: $0) } ?? IntakeSource.iosApp.rawValue
                let updatedAt = indexMap["ZUPDATEDAT"].flatMap { col -> Date? in
                    guard sqlite3_column_type(stmt, col) != SQLITE_NULL else { return nil }
                    return Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, col))
                }
                let containerID = indexMap["ZCONTAINERID"].flatMap { readUUID(from: stmt, column: $0) }
                let iconOverride = indexMap["ZCONTAINERICONOVERRIDE"].flatMap { readString(from: stmt, column: $0) }
                let colorHex = indexMap["ZCONTAINERCOLORHEX"].flatMap { readString(from: stmt, column: $0) }

                logRows.append(
                    RecoveredLegacyStoreData.LogRow(
                        id: id,
                        timestamp: timestamp,
                        amountMl: amountMl,
                        containerType: containerType,
                        source: source,
                        updatedAt: updatedAt,
                        containerID: containerID,
                        containerIconOverride: iconOverride,
                        containerColorHex: colorHex
                    )
                )
            }
        }

        var containerRows: [RecoveredLegacyStoreData.ContainerRow] = []
        let containerColumns = tableColumns(named: "ZCUSTOMCONTAINER", in: db)
        if containerColumns.contains("ZNAME"), containerColumns.contains("ZAMOUNTML") {
            let selectableContainerCols = [
                "ZID", "ZNAME", "ZAMOUNTML", "ZICON", "ZCOLORHEX", "ZSORTORDER", "ZISACTIVE", "ZPRESETKEY"
            ].filter { containerColumns.contains($0) }

            let containerQuery = "SELECT \(selectableContainerCols.joined(separator: ", ")) FROM ZCUSTOMCONTAINER;"
            var cStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, containerQuery, -1, &cStmt, nil) == SQLITE_OK, let cStmt {
                defer { sqlite3_finalize(cStmt) }
                let cMap = Dictionary(uniqueKeysWithValues: selectableContainerCols.enumerated().map { ($1, Int32($0)) })

                while sqlite3_step(cStmt) == SQLITE_ROW {
                    guard let nameIdx = cMap["ZNAME"], let amtIdx = cMap["ZAMOUNTML"],
                          let name = readString(from: cStmt, column: nameIdx) else { continue }
                    let amountMl = sqlite3_column_double(cStmt, amtIdx)
                    let id = cMap["ZID"].flatMap { readUUID(from: cStmt, column: $0) } ?? UUID()
                    let icon = cMap["ZICON"].flatMap { readString(from: cStmt, column: $0) } ?? "drop.fill"
                    let colorHex = cMap["ZCOLORHEX"].flatMap { readString(from: cStmt, column: $0) } ?? "#007AFF"
                    let sortOrder = cMap["ZSORTORDER"].map { Int(sqlite3_column_int(cStmt, $0)) } ?? 0
                    let isActive = cMap["ZISACTIVE"].map { sqlite3_column_int(cStmt, $0) != 0 } ?? true
                    let presetKey = cMap["ZPRESETKEY"].flatMap { readString(from: cStmt, column: $0) }

                    containerRows.append(
                        RecoveredLegacyStoreData.ContainerRow(
                            id: id,
                            name: name,
                            amountMl: amountMl,
                            icon: icon,
                            colorHex: colorHex,
                            sortOrder: sortOrder,
                            isActive: isActive,
                            presetKey: presetKey
                        )
                    )
                }
            }
        }

        return RecoveredLegacyStoreData(logs: logRows, containers: containerRows)
    }

    private static func tableColumns(named tableName: String, in db: OpaquePointer) -> Set<String> {
        var columns = Set<String>()
        var stmt: OpaquePointer?
        let query = "PRAGMA table_info(\(tableName));"
        if sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let namePtr = sqlite3_column_text(stmt, 1) {
                    columns.insert(String(cString: namePtr).uppercased())
                }
            }
        }
        return columns
    }

    private static func readUUID(from stmt: OpaquePointer, column: Int32) -> UUID? {
        let colType = sqlite3_column_type(stmt, column)
        if colType == SQLITE_BLOB,
           let ptr = sqlite3_column_blob(stmt, column),
           sqlite3_column_bytes(stmt, column) == 16 {
            var bytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            withUnsafeMutableBytes(of: &bytes) { dest in
                dest.copyMemory(from: UnsafeRawBufferPointer(start: ptr, count: 16))
            }
            return UUID(uuid: bytes)
        }
        if colType == SQLITE_TEXT, let text = readString(from: stmt, column: column) {
            return UUID(uuidString: text)
        }
        return nil
    }

    private static func readString(from stmt: OpaquePointer, column: Int32) -> String? {
        guard sqlite3_column_type(stmt, column) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, column) else {
            return nil
        }
        return String(cString: cStr)
    }
}
