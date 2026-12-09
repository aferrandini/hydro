import Foundation

/// Pure Swift value-type snapshot of a `WaterLog` entry used across all local intelligence engines.
struct HydrationLogSample: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let amountMl: Double
    let containerType: String
    let source: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        amountMl: Double,
        containerType: String = "Glass",
        source: String = IntakeSource.iosApp.rawValue
    ) {
        self.id = id
        self.timestamp = timestamp
        self.amountMl = amountMl
        self.containerType = containerType
        self.source = source
    }

    init(from log: WaterLog) {
        self.id = log.id
        self.timestamp = log.timestamp
        self.amountMl = log.amountMl
        self.containerType = log.containerType
        self.source = log.source
    }
}

/// Confidence rating emitted by local statistical intelligence engines when evaluating sample sufficiency.
enum IntelligenceConfidence: Int, Comparable, Codable, CaseIterable, Sendable {
    case insufficient = 0
    case low = 1
    case medium = 2
    case high = 3

    static func < (lhs: IntelligenceConfidence, rhs: IntelligenceConfidence) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var localizedLabel: String {
        localizedLabel(locale: nil)
    }

    func localizedLabel(locale: Locale?) -> String {
        switch self {
        case .insufficient:
            return L10n.string("Insufficient data", locale: locale)
        case .low:
            return L10n.string("Low confidence", locale: locale)
        case .medium:
            return L10n.string("Medium confidence", locale: locale)
        case .high:
            return L10n.string("High confidence", locale: locale)
        }
    }
}
