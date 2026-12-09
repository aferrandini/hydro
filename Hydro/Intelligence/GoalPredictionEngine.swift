import Foundation

/// Outcome state of `GoalPredictionEngine`.
enum GoalPredictionStatus: String, Equatable, Sendable {
    case goalAlreadyReached
    case predicted
    case outsideActiveWindow
    case insufficientData
}

/// Calm, deterministic daily completion forecast generated locally from pace and habit signals.
struct GoalPrediction: Equatable, Sendable {
    let status: GoalPredictionStatus
    let predictedCompletionDate: Date?
    let estimatedRemainingMinutes: Double?
    let remainingMl: Double
    let effectiveHourlyRateMl: Double?
    let reliability: IntelligenceConfidence
}

/// Predicts daily goal completion without ever guessing on insufficient data or pressuring rapid drinking.
enum GoalPredictionEngine {
    /// Minimum elapsed minutes before extrapolating a rate from a single today log without habit history.
    private static let minSingleLogElapsedMinutes: Double = 30.0
    /// Minimum hourly pace (`ml/h`) considered meaningful for projecting completion.
    private static let minMeaningfulRateMlPerHour: Double = 10.0

    static func predict(
        remainingMl: Double,
        todayLogs: [HydrationLogSample],
        habitProfile: HabitProfile,
        paceEvaluation: PaceEvaluation,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> GoalPrediction {
        let remaining = max(0.0, remainingMl)

        // 1. Already met
        if paceEvaluation.isGoalReached || remaining <= 0.0 {
            return GoalPrediction(
                status: .goalAlreadyReached,
                predictedCompletionDate: nil,
                estimatedRemainingMinutes: 0.0,
                remainingMl: 0.0,
                effectiveHourlyRateMl: nil,
                reliability: .high
            )
        }

        // 2. If active window already closed (`now >= activeWindowEnd`), don't project late-night completion.
        if now >= paceEvaluation.activeWindowEnd {
            if todayLogs.isEmpty && !habitProfile.hasSufficientData {
                return GoalPrediction(
                    status: .insufficientData,
                    predictedCompletionDate: nil,
                    estimatedRemainingMinutes: nil,
                    remainingMl: remaining,
                    effectiveHourlyRateMl: nil,
                    reliability: .insufficient
                )
            }
            return GoalPrediction(
                status: .outsideActiveWindow,
                predictedCompletionDate: nil,
                estimatedRemainingMinutes: nil,
                remainingMl: remaining,
                effectiveHourlyRateMl: nil,
                reliability: habitProfile.hasSufficientData ? habitProfile.confidence : .low
            )
        }

        let validTodayLogs = todayLogs
            .filter { $0.amountMl.isFinite && $0.amountMl > 0 && $0.timestamp <= now }
            .sorted { $0.timestamp < $1.timestamp }

        // 3. Observed rate from today's intakes
        let observedRate = computeObservedHourlyRate(
            todayLogs: validTodayLogs,
            windowStart: paceEvaluation.activeWindowStart,
            now: now,
            hasHabitFallback: habitProfile.hasSufficientData
        )

        // 4. Historical learned rate across remaining active hours
        let learnedRate = computeLearnedHourlyRate(
            habitProfile: habitProfile,
            now: now,
            windowEnd: paceEvaluation.activeWindowEnd,
            calendar: calendar
        )

        // 5. Strict insufficient-data guard
        let effectiveRate: Double?
        let reliability: IntelligenceConfidence
        switch (observedRate, learnedRate) {
        case let (.some(obs), .some(hist)):
            // Blend today's observed pace with learned habit baseline
            let todayWeight = validTodayLogs.count >= 3 ? 0.65 : 0.45
            effectiveRate = (obs * todayWeight) + (hist * (1.0 - todayWeight))
            if habitProfile.confidence == .high && validTodayLogs.count >= 2 {
                reliability = .high
            } else if habitProfile.confidence >= .medium || validTodayLogs.count >= 3 {
                reliability = .medium
            } else {
                reliability = .low
            }
        case let (.some(obs), .none):
            effectiveRate = obs
            reliability = validTodayLogs.count >= 3 ? .medium : .low
        case let (.none, .some(hist)):
            effectiveRate = hist
            reliability = habitProfile.confidence >= .medium ? .medium : .low
        case (.none, .none):
            return GoalPrediction(
                status: .insufficientData,
                predictedCompletionDate: nil,
                estimatedRemainingMinutes: nil,
                remainingMl: remaining,
                effectiveHourlyRateMl: nil,
                reliability: .insufficient
            )
        }

        guard let rate = effectiveRate, rate >= minMeaningfulRateMlPerHour else {
            return GoalPrediction(
                status: .insufficientData,
                predictedCompletionDate: nil,
                estimatedRemainingMinutes: nil,
                remainingMl: remaining,
                effectiveHourlyRateMl: nil,
                reliability: .insufficient
            )
        }

        let estimatedMinutes = (remaining / rate) * 60.0
        let candidateDate = now.addingTimeInterval(estimatedMinutes * 60.0)

        // Only emit a concrete completion time when it fits calmly inside the remaining active window.
        guard candidateDate <= paceEvaluation.activeWindowEnd else {
            return GoalPrediction(
                status: .outsideActiveWindow,
                predictedCompletionDate: nil,
                estimatedRemainingMinutes: estimatedMinutes,
                remainingMl: remaining,
                effectiveHourlyRateMl: rate,
                reliability: reliability
            )
        }

        return GoalPrediction(
            status: .predicted,
            predictedCompletionDate: candidateDate,
            estimatedRemainingMinutes: estimatedMinutes,
            remainingMl: remaining,
            effectiveHourlyRateMl: rate,
            reliability: reliability
        )
    }

    // MARK: - Rate Helpers

    private static func computeObservedHourlyRate(
        todayLogs: [HydrationLogSample],
        windowStart: Date,
        now: Date,
        hasHabitFallback: Bool
    ) -> Double? {
        guard !todayLogs.isEmpty else { return nil }

        // Never extrapolate a rate from 0 or 1 today log unless historical habits exist.
        if todayLogs.count < 2 && !hasHabitFallback {
            return nil
        }

        let anchorStart = min(windowStart, todayLogs.first!.timestamp)
        let elapsedMinutes = max(0.0, now.timeIntervalSince(anchorStart) / 60.0)
        if todayLogs.count < 2 && elapsedMinutes < minSingleLogElapsedMinutes {
            return nil
        }

        let totalMl = todayLogs.reduce(0.0) { $0 + $1.amountMl }
        let effectiveHours = max(0.5, elapsedMinutes / 60.0)
        return totalMl / effectiveHours
    }

    private static func computeLearnedHourlyRate(
        habitProfile: HabitProfile,
        now: Date,
        windowEnd: Date,
        calendar: Calendar
    ) -> Double? {
        guard habitProfile.hasSufficientData else { return nil }

        let remainingHours = max(1.0, windowEnd.timeIntervalSince(now) / 3600.0)
        let startHour = calendar.component(.hour, from: now)
        let hourSteps = max(1, Int(ceil(remainingHours)))

        var scheduledHourSum = 0.0
        for offset in 0..<min(24, hourSteps) {
            let hour = (startHour + offset) % 24
            scheduledHourSum += habitProfile.hourlyAverageMl[hour] ?? 0.0
        }

        let hourlyFromProfile = scheduledHourSum / Double(min(24, hourSteps))
        if hourlyFromProfile >= minMeaningfulRateMlPerHour {
            return hourlyFromProfile
        }

        if let emaDaily = habitProfile.emaDailyIntakeMl, emaDaily > 0 {
            return emaDaily / 14.0
        }
        return nil
    }
}
