import Foundation
import SwiftData
#if canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
import SwiftUI
import UniformTypeIdentifiers
#endif

/// Date range selector for CSV and JSON hydration exports.
enum ExportTimeRange: String, CaseIterable, Identifiable, Sendable {
    case allTime
    case last30Days
    case last12Months

    var id: String { rawValue }

    var localizedTitle: String {
        localizedTitle(locale: nil)
    }

    func localizedTitle(locale: Locale?) -> String {
        switch self {
        case .allTime:
            return L10n.string("All History", locale: locale)
        case .last30Days:
            return L10n.string("Last 30 Days", locale: locale)
        case .last12Months:
            return L10n.string("Last 12 Months", locale: locale)
        }
    }

    func cutoffDate(referenceDate: Date = .now, calendar: Calendar = .current) -> Date? {
        let todayStart = calendar.startOfDay(for: referenceDate)
        switch self {
        case .allTime:
            return nil
        case .last30Days:
            return calendar.date(byAdding: .day, value: -29, to: todayStart)
        case .last12Months:
            return calendar.date(byAdding: .month, value: -11, to: todayStart)
        }
    }

    func filter(
        _ logs: [WaterLog],
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [WaterLog] {
        let cutoff = cutoffDate(referenceDate: referenceDate, calendar: calendar)
        return logs
            .filter { log in
                guard let cutoff else { return true }
                return log.timestamp >= cutoff
            }
            .sorted { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }
}

/// Typed validation/decoding errors raised during JSON backup export or import.
enum DataExportError: Error, Equatable, LocalizedError {
    case invalidBackupFormat
    case unsupportedSchemaVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidBackupFormat:
            return L10n.string("The selected file is not a valid Hydro JSON backup.")
        case .unsupportedSchemaVersion(let version):
            return L10n.string("Backup version \(version) is not supported by this version of Hydro.")
        }
    }
}

/// Versioned JSON backup container DTO.
struct HydroBackupContainerDTO: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let amountMl: Double
    let icon: String
    let colorHex: String
    let sortOrder: Int
    let isActive: Bool
    let presetKey: String?

    init(
        id: UUID,
        name: String,
        amountMl: Double,
        icon: String,
        colorHex: String,
        sortOrder: Int,
        isActive: Bool,
        presetKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.amountMl = amountMl
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isActive = isActive
        self.presetKey = presetKey
    }

    init(from container: CustomContainer) {
        self.id = container.id
        self.name = container.name
        self.amountMl = container.amountMl
        self.icon = container.icon
        self.colorHex = container.colorHex
        self.sortOrder = container.sortOrder
        self.isActive = container.isActive
        self.presetKey = container.presetKey
    }

    func toCustomContainer() -> CustomContainer {
        CustomContainer(
            id: id,
            name: name,
            amountMl: amountMl,
            icon: icon,
            colorHex: colorHex,
            sortOrder: sortOrder,
            isActive: isActive,
            presetKey: presetKey
        )
    }
}

/// Versioned JSON backup log DTO.
struct HydroBackupLogDTO: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let timestamp: Date
    let amountMl: Double
    let containerType: String
    let source: String
    let updatedAt: Date?
    let containerID: UUID?
    let containerIconOverride: String?
    let containerColorHex: String?

    init(
        id: UUID,
        timestamp: Date,
        amountMl: Double,
        containerType: String,
        source: String = IntakeSource.iosApp.rawValue,
        updatedAt: Date? = nil,
        containerID: UUID? = nil,
        containerIconOverride: String? = nil,
        containerColorHex: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.amountMl = amountMl
        self.containerType = containerType
        self.source = source
        self.updatedAt = updatedAt
        self.containerID = containerID
        self.containerIconOverride = containerIconOverride
        self.containerColorHex = containerColorHex
    }

    init(from log: WaterLog) {
        self.id = log.id
        self.timestamp = log.timestamp
        self.amountMl = log.amountMl
        self.containerType = log.containerType
        self.source = log.source
        self.updatedAt = log.updatedAt
        self.containerID = log.containerID
        self.containerIconOverride = log.containerIconOverride
        self.containerColorHex = log.containerColorHex
    }

    func toWaterLog() -> WaterLog {
        WaterLog(
            id: id,
            timestamp: timestamp,
            amountMl: amountMl,
            containerType: containerType,
            source: source,
            updatedAt: updatedAt,
            containerID: containerID,
            containerIconOverride: containerIconOverride,
            containerColorHex: containerColorHex
        )
    }
}

/// Versioned JSON backup envelope exported and imported by `DataExportService`.
struct HydroBackupDocument: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let exportedAt: Date
    let appVersion: String
    let dailyGoalMl: Double
    let containers: [HydroBackupContainerDTO]
    let logs: [HydroBackupLogDTO]

    init(
        schemaVersion: Int = currentSchemaVersion,
        exportedAt: Date = .now,
        appVersion: String,
        dailyGoalMl: Double,
        containers: [HydroBackupContainerDTO],
        logs: [HydroBackupLogDTO]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.dailyGoalMl = dailyGoalMl
        self.containers = containers
        self.logs = logs
    }
}

/// Counts returned after safe duplicate-free JSON backup import.
struct BackupImportResult: Equatable, Sendable {
    let importedLogsCount: Int
    let skippedDuplicateLogsCount: Int
    let importedContainersCount: Int
    let skippedDuplicateContainersCount: Int
    let backupDailyGoalMl: Double?
}

/// Pure Foundation & SwiftData export/import service supporting RFC 4180 CSV (with formula-injection protection)
/// and versioned JSON backups with safe duplicate-free merge import.
enum DataExportService {
    static let csvHeader = "id,timestamp_iso8601,amount_ml,container_type,source,updated_at,container_id"

    // MARK: - CSV Export

    /// Generates an RFC 4180 UTF-8 CSV document with formula-injection neutralization (`=`, `+`, `-`, `@`, `\t`, `\r`).
    static func generateCSV(
        logs: [WaterLog],
        range: ExportTimeRange = .allTime,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> String {
        let filtered = range.filter(logs, referenceDate: referenceDate, calendar: calendar)
        var lines: [String] = [csvHeader]
        lines.reserveCapacity(filtered.count + 1)

        for log in filtered {
            let idField = csvEscape(log.id.uuidString)
            let timestampField = csvEscape(formatISO8601(log.timestamp))
            let amountField = csvEscape(formatAmount(log.amountMl))
            let containerField = csvEscape(log.containerType)
            let sourceField = csvEscape(log.source)
            let updatedAtField = csvEscape(log.updatedAt.map(formatISO8601) ?? "")
            let containerIDField = csvEscape(log.containerID?.uuidString ?? "")

            lines.append([
                idField,
                timestampField,
                amountField,
                containerField,
                sourceField,
                updatedAtField,
                containerIDField
            ].joined(separator: ","))
        }

        return lines.joined(separator: "\n")
    }

    static func generateCSVData(
        logs: [WaterLog],
        range: ExportTimeRange = .allTime,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Data {
        Data(generateCSV(logs: logs, range: range, referenceDate: referenceDate, calendar: calendar).utf8)
    }

    /// Escapes a CSV field per RFC 4180 and neutralizes spreadsheet formula-injection prefixes.
    static func csvEscape(_ rawValue: String) -> String {
        var sanitized = rawValue
        if let first = sanitized.first,
           first == "=" || first == "+" || first == "-" || first == "@" || first == "\t" || first == "\r" {
            sanitized = "'" + sanitized
        }

        if sanitized.contains(",") || sanitized.contains("\"") || sanitized.contains("\n") || sanitized.contains("\r") {
            let doubledQuotes = sanitized.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(doubledQuotes)\""
        }
        return sanitized
    }

    // MARK: - JSON Backup Export

    static func generateBackupDocument(
        logs: [WaterLog],
        containers: [CustomContainer],
        dailyGoalMl: Double,
        range: ExportTimeRange = .allTime,
        appVersion: String = currentAppVersion(),
        exportedAt: Date = .now,
        calendar: Calendar = .current
    ) -> HydroBackupDocument {
        let filteredLogs = range.filter(logs, referenceDate: exportedAt, calendar: calendar)
        let sortedContainers = containers.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return HydroBackupDocument(
            schemaVersion: HydroBackupDocument.currentSchemaVersion,
            exportedAt: exportedAt,
            appVersion: appVersion,
            dailyGoalMl: dailyGoalMl,
            containers: sortedContainers.map(HydroBackupContainerDTO.init(from:)),
            logs: filteredLogs.map(HydroBackupLogDTO.init(from:))
        )
    }

    static func generateJSON(
        logs: [WaterLog],
        containers: [CustomContainer],
        dailyGoalMl: Double,
        range: ExportTimeRange = .allTime,
        appVersion: String = currentAppVersion(),
        exportedAt: Date = .now,
        calendar: Calendar = .current
    ) throws -> Data {
        let document = generateBackupDocument(
            logs: logs,
            containers: containers,
            dailyGoalMl: dailyGoalMl,
            range: range,
            appVersion: appVersion,
            exportedAt: exportedAt,
            calendar: calendar
        )
        let encoder = makeJSONEncoder()
        return try encoder.encode(document)
    }

    // MARK: - JSON Backup Import (Safe Duplicate-Free Merge)

    @MainActor
    @discardableResult
    static func importJSONBackup(
        data: Data,
        into modelContext: ModelContext,
        widgetDefaults: UserDefaults? = nil,
        reloadWidgetsHandler: (() -> Void)? = nil
    ) throws -> BackupImportResult {
        let decoder = makeJSONDecoder()
        let document: HydroBackupDocument
        do {
            document = try decoder.decode(HydroBackupDocument.self, from: data)
        } catch {
            throw DataExportError.invalidBackupFormat
        }

        guard document.schemaVersion >= 1 && document.schemaVersion <= HydroBackupDocument.currentSchemaVersion else {
            throw DataExportError.unsupportedSchemaVersion(document.schemaVersion)
        }

        let existingContainers = (try? modelContext.fetch(FetchDescriptor<CustomContainer>())) ?? []
        var knownContainerIDs = Set(existingContainers.map(\.id))
        var knownPresetKeys = Set(existingContainers.compactMap { $0.presetKey?.lowercased() }.filter { !$0.isEmpty })

        var importedContainers = 0
        var skippedContainers = 0

        for dto in document.containers {
            let trimmedName = dto.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty,
                  dto.amountMl.isFinite,
                  dto.amountMl > 0,
                  dto.amountMl <= HydrationCalculator.maxSingleIntakeMl else {
                skippedContainers += 1
                continue
            }

            let matchesID = knownContainerIDs.contains(dto.id)
            let matchesPreset: Bool = {
                guard let key = dto.presetKey?.lowercased(), !key.isEmpty else { return false }
                return knownPresetKeys.contains(key)
            }()

            if matchesID || matchesPreset {
                skippedContainers += 1
                continue
            }

            modelContext.insert(dto.toCustomContainer())
            knownContainerIDs.insert(dto.id)
            if let key = dto.presetKey?.lowercased(), !key.isEmpty {
                knownPresetKeys.insert(key)
            }
            importedContainers += 1
        }

        let existingLogs = (try? modelContext.fetch(FetchDescriptor<WaterLog>())) ?? []
        var knownLogIDs = Set(existingLogs.map(\.id))

        var importedLogs = 0
        var skippedLogs = 0

        for dto in document.logs {
            let trimmedType = dto.containerType.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedType.isEmpty,
                  dto.amountMl.isFinite,
                  dto.amountMl > 0,
                  dto.amountMl <= HydrationCalculator.maxSingleIntakeMl else {
                skippedLogs += 1
                continue
            }

            guard !knownLogIDs.contains(dto.id) else {
                skippedLogs += 1
                continue
            }

            modelContext.insert(dto.toWaterLog())
            knownLogIDs.insert(dto.id)
            importedLogs += 1
        }

        if importedContainers > 0 || importedLogs > 0 {
            try modelContext.save()
        }

        #if os(iOS) || os(watchOS)
        let resolvedDefaults = widgetDefaults ?? HydroWidgetStore.sharedDefaults()
        let service = HydrationService(
            modelContext: modelContext,
            watchSyncManager: nil,
            defaults: resolvedDefaults,
            widgetDefaults: resolvedDefaults,
            reloadWidgetsHandler: reloadWidgetsHandler
        )
        service.refreshWidgetSnapshot(
            dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: resolvedDefaults),
            forceReload: true
        )
        #else
        if let widgetDefaults {
            let service = HydrationService(
                modelContext: modelContext,
                watchSyncManager: nil,
                defaults: widgetDefaults,
                widgetDefaults: widgetDefaults,
                reloadWidgetsHandler: reloadWidgetsHandler
            )
            service.refreshWidgetSnapshot(
                dailyGoalMl: HydroWidgetStore.effectiveDailyGoalMl(userDefaults: widgetDefaults),
                forceReload: true
            )
        }
        #endif

        let validGoal: Double? = (document.dailyGoalMl >= HydrationCalculator.minDailyGoalMl &&
                                document.dailyGoalMl <= HydrationCalculator.maxDailyGoalMl)
            ? document.dailyGoalMl
            : nil

        return BackupImportResult(
            importedLogsCount: importedLogs,
            skippedDuplicateLogsCount: skippedLogs,
            importedContainersCount: importedContainers,
            skippedDuplicateContainersCount: skippedContainers,
            backupDailyGoalMl: validGoal
        )
    }

    // MARK: - File Naming & Temp Export Helpers

    static func defaultFileName(format: String, range: ExportTimeRange, date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStamp = formatter.string(from: date)
        return "Hydro_\(range.rawValue)_\(dateStamp).\(format)"
    }

    static func writeTemporaryExportFile(
        data: Data,
        fileName: String,
        fileManager: FileManager = .default
    ) throws -> URL {
        let dir = fileManager.temporaryDirectory.appendingPathComponent("HydroExports", isDirectory: true)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let targetURL = dir.appendingPathComponent(fileName)
        try data.write(to: targetURL, options: [.atomic])
        return targetURL
    }

    // MARK: - Private Formatting & Codecs

    static func currentAppVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private static func formatAmount(_ amount: Double) -> String {
        if abs(amount - amount.rounded()) < 0.001 {
            return String(Int(amount.rounded()))
        }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), amount)
    }

    private static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatISO8601(date))
        }
        return encoder
    }

    private static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)

            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) {
                return date
            }

            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: string) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date string: \(string)"
            )
        }
        return decoder
    }
}

#if canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
/// SwiftUI `FileDocument` wrapper enabling `.fileExporter` for CSV and JSON backups.
struct HydroExportDocument: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }

    let data: Data
    let contentType: UTType

    init(data: Data, contentType: UTType) {
        self.data = data
        self.contentType = contentType
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
        self.contentType = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
#endif
