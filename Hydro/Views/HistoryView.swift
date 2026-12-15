import SwiftUI
import SwiftData
import Charts

/// Displays hydration trends powered by `StatisticsEngine`, a 7-day Swift Charts bar graph with daily goal `RuleMark`,
/// streak & compliance metrics distinguishing no-data days from below-goal days, and an editable chronological history list.
struct HistoryView: View {
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    @Query(sort: \WaterLog.timestamp, order: .reverse)
    private var allLogs: [WaterLog]

    @State private var selectedRange: HistoryTimeRange = .sevenDays
    @State private var editingLog: WaterLog?
    @State private var pendingDeleteLog: WaterLog?

    // MARK: - Chart Point Models

    struct DayIntake: Identifiable {
        let id: Date
        let date: Date
        let dayLabel: String
        let totalMl: Double
        let status: DayCompletionStatus
    }

    // MARK: - Computed Properties

    private var logSamples: [HydrationLogSample] {
        allLogs.map(HydrationLogSample.init(from:))
    }

    private var statsSummary: HydrationStatisticsSummary {
        StatisticsEngine.summarize(logs: logSamples, dailyGoalMl: dailyGoalMl)
    }

    private var habitProfile: HabitProfile {
        HabitLearningEngine.analyze(logs: logSamples, referenceDate: .now)
    }

    private var activeComparison: PeriodComparison {
        switch selectedRange {
        case .sevenDays:
            return statsSummary.weeklyComparison
        case .thirtyDays:
            return statsSummary.monthlyComparison
        case .twelveMonths:
            return statsSummary.yearlyComparison
        }
    }

    private var selectedPeriodComparisonLabel: String {
        switch selectedRange {
        case .sevenDays:
            return L10n.string("vs prev 7d")
        case .thirtyDays:
            return L10n.string("vs prev 30d")
        case .twelveMonths:
            return L10n.string("vs prev 12m")
        }
    }

    private var selectedPeriodAverageTitle: String {
        switch selectedRange {
        case .sevenDays:
            return L10n.string("7-Day Avg")
        case .thirtyDays:
            return L10n.string("30-Day Avg")
        case .twelveMonths:
            return L10n.string("12-Month Avg")
        }
    }

    private var last7DaysData: [DayIntake] {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateFormat = "EEE"

        return statsSummary.last7Days.map { day in
            let label: String
            if calendar.isDateInToday(day.date) {
                label = L10n.string("Today")
            } else if calendar.isDateInYesterday(day.date) {
                label = L10n.string("Yest.")
            } else {
                label = formatter.string(from: day.date)
            }

            return DayIntake(
                id: day.date,
                date: day.date,
                dayLabel: label,
                totalMl: day.totalMl,
                status: day.status
            )
        }
    }

    private var groupedLogsByDay: [(date: Date, logs: [WaterLog])] {
        HydrationCalculator.groupedLogsByDay(allLogs)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // Time Horizon Selector (7D / 30D / 12M)
                    Picker(L10n.string("Time Range"), selection: $selectedRange) {
                        ForEach(HistoryTimeRange.allCases) { range in
                            Text(range.localizedShortTitle).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.string("Select history time range"))

                    // Evolution Chart Card
                    chartCard

                    // StatisticsEngine Summary Metrics Grid
                    summaryMetricsGrid

                    // Interactive Monthly Calendar Card
                    HistoryCalendarCard(
                        logs: logSamples,
                        dailyGoalMl: dailyGoalMl,
                        referenceDate: .now
                    )

                    // 24-Hour Intake Distribution Card
                    HourlyDistributionCard(
                        hourlyDistribution: statsSummary.hourlyDistribution,
                        peakHours: habitProfile.peakHours,
                        hasHabitProfileData: habitProfile.hasSufficientData
                    )

                    // Grouped Chronological Past Logs
                    groupedHistorySection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .navigationTitle(L10n.string("History"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .sheet(item: $editingLog) { log in
                CustomIntakeSheet(editingLog: log)
            }
            .alert(L10n.string("Delete Hydration Log?"), isPresented: Binding(
                get: { pendingDeleteLog != nil },
                set: { if !$0 { pendingDeleteLog = nil } }
            )) {
                Button(L10n.string("Cancel"), role: .cancel) {
                    pendingDeleteLog = nil
                }
                Button(L10n.string("Delete"), role: .destructive) {
                    if let target = pendingDeleteLog {
                        deleteLog(target)
                    }
                    pendingDeleteLog = nil
                }
            } message: {
                if let target = pendingDeleteLog {
                    let amountText = HydrationVolumeFormatter.format(amountMl: target.amountMl, preference: volumeUnitPreference)
                    Text(L10n.string("Remove \(amountText) (\(target.localizedContainerName))?"))
                }
            }
        }
    }

    // MARK: - Subviews

    private var chartTitle: String {
        switch selectedRange {
        case .sevenDays:
            return L10n.string("7-Day Intake Trend")
        case .thirtyDays:
            return L10n.string("30-Day Intake Trend")
        case .twelveMonths:
            return L10n.string("12-Month Daily Average")
        }
    }

    private var chartGoalBadgeText: String {
        switch selectedRange {
        case .sevenDays:
            let metCount = statsSummary.last7Days.filter { $0.status == .goalMet }.count
            return L10n.string("\(metCount)/7 Days Met")
        case .thirtyDays:
            let metCount = statsSummary.last30Days.filter { $0.status == .goalMet }.count
            return L10n.string("\(metCount)/30 Days Met")
        case .twelveMonths:
            let metCount = statsSummary.last12Months.filter { $0.status == .goalMet }.count
            return L10n.string("\(metCount)/12 Months Met")
        }
    }

    private var chartNoDataCount: Int {
        switch selectedRange {
        case .sevenDays:
            return statsSummary.last7Days.filter { $0.status == .noData }.count
        case .thirtyDays:
            return statsSummary.last30Days.filter { $0.status == .noData }.count
        case .twelveMonths:
            return statsSummary.last12Months.filter { $0.status == .noData }.count
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(chartTitle)
                        .font(.headline)

                    let goalText = HydrationVolumeFormatter.format(amountMl: dailyGoalMl, preference: volumeUnitPreference)
                    Text(L10n.string("Goal: \(goalText) / day"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Goal met badge
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.green)
                    Text(chartGoalBadgeText)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Adaptive Evolution Swift Chart
            selectedRangeChart
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                        AxisTick()
                        if let ml = value.as(Double.self) {
                            AxisValueLabel {
                                Text(HydrationVolumeFormatter.format(amountMl: ml, preference: volumeUnitPreference, compact: true))
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 220)
                .padding(.top, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(chartTitle)
                .accessibilityValue("\(chartGoalBadgeText). \(L10n.string("Goal: \(HydrationVolumeFormatter.format(amountMl: dailyGoalMl, preference: volumeUnitPreference)) / day"))")

            // Legend distinguishing Goal Met, Below Goal, and No Data
            HStack(spacing: 14) {
                legendItem(color: .green, label: DayCompletionStatus.goalMet.localizedTitle)
                legendItem(color: .hydroBlue, label: DayCompletionStatus.belowGoal.localizedTitle)
                if chartNoDataCount > 0 {
                    let noDataText = selectedRange == .twelveMonths
                        ? L10n.string("\(chartNoDataCount)m no data")
                        : L10n.string("\(chartNoDataCount)d no data")
                    legendItem(color: .gray.opacity(0.45), label: noDataText)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
    }

    @ViewBuilder
    private var selectedRangeChart: some View {
        switch selectedRange {
        case .sevenDays:
            Chart {
                goalRuleMark

                ForEach(last7DaysData) { item in
                    BarMark(
                        x: .value(L10n.string("Day"), item.dayLabel),
                        y: .value(L10n.string("Intake"), item.totalMl)
                    )
                    .foregroundStyle(barGradient(for: item.status))
                    .cornerRadius(6, style: .continuous)
                    .annotation(position: .top, alignment: .center) {
                        if item.status == .noData {
                            Text("—")
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                        } else if item.totalMl > 0 {
                            Text(HydrationVolumeFormatter.displayParts(
                                amountMl: item.totalMl,
                                preference: volumeUnitPreference,
                                compact: true
                            ).valueText)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(position: .bottom) { _ in
                    AxisTick()
                    AxisValueLabel()
                        .font(.caption)
                }
            }

        case .thirtyDays:
            Chart {
                goalRuleMark

                ForEach(statsSummary.last30Days) { day in
                    BarMark(
                        x: .value(L10n.string("Day"), day.date, unit: .day),
                        y: .value(L10n.string("Intake"), day.totalMl)
                    )
                    .foregroundStyle(barGradient(for: day.status))
                    .cornerRadius(3, style: .continuous)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    AxisTick()
                    if let date = value.as(Date.self) {
                        AxisValueLabel {
                            Text(date.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.caption2)
                        }
                    }
                }
            }

        case .twelveMonths:
            Chart {
                goalRuleMark

                ForEach(statsSummary.last12Months) { month in
                    BarMark(
                        x: .value(L10n.string("Month"), month.monthStart, unit: .month),
                        y: .value(L10n.string("Daily Avg"), month.averageMlPerActiveDay)
                    )
                    .foregroundStyle(barGradient(for: month.status))
                    .cornerRadius(4, style: .continuous)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    AxisTick()
                    if let date = value.as(Date.self) {
                        AxisValueLabel {
                            Text(date.formatted(.dateTime.month(.abbreviated)))
                                .font(.caption2)
                        }
                    }
                }
            }
        }
    }

    private var goalRuleMark: some ChartContent {
        RuleMark(y: .value(L10n.string("Daily Goal"), dailyGoalMl))
            .foregroundStyle(Color.red.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .annotation(position: .top, alignment: .trailing) {
                let goalText = HydrationVolumeFormatter.format(amountMl: dailyGoalMl, preference: volumeUnitPreference)
                Text(L10n.string("Goal \(goalText)"))
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.red)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.appBackground.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
        }
    }

    private func barGradient(for status: DayCompletionStatus) -> LinearGradient {
        switch status {
        case .goalMet:
            return LinearGradient(colors: [Color.green, Color.mint], startPoint: .top, endPoint: .bottom)
        case .belowGoal:
            return LinearGradient(colors: [Color.hydroBlue, Color.hydroCyan], startPoint: .top, endPoint: .bottom)
        case .noData:
            return LinearGradient(colors: [Color.gray.opacity(0.25), Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var summaryMetricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            metricCard(
                title: L10n.string("Active Avg"),
                value: HydrationVolumeFormatter.format(
                    amountMl: statsSummary.averageMlPerActiveDay,
                    preference: volumeUnitPreference
                ),
                subtitle: formattedComparison(statsSummary.weeklyComparison.deltaPercent, periodLabel: L10n.string("vs prev 7d")),
                icon: "drop.degreesign.fill",
                color: .hydroBlue
            )

            metricCard(
                title: L10n.string("Compliance"),
                value: "\(Int(statsSummary.compliancePercentage.rounded()))%",
                subtitle: L10n.string("\(statsSummary.daysGoalMetCount)/\(statsSummary.daysWithDataCount) active days"),
                icon: "checkmark.circle.fill",
                color: .green
            )

            metricCard(
                title: L10n.string("Best Streak"),
                value: L10n.string("\(statsSummary.bestStreakDays) days"),
                subtitle: L10n.string("Current: \(statsSummary.currentStreakDays) d"),
                icon: "flame.fill",
                color: .orange
            )

            metricCard(
                title: selectedPeriodAverageTitle,
                value: HydrationVolumeFormatter.format(
                    amountMl: activeComparison.currentPeriodAverageMl,
                    preference: volumeUnitPreference
                ),
                subtitle: formattedComparison(activeComparison.deltaPercent, periodLabel: selectedPeriodComparisonLabel),
                icon: "chart.line.uptrend.xyaxis",
                color: .hydroTeal
            )
        }
    }

    private func formattedComparison(_ deltaPercent: Double?, periodLabel: String) -> String {
        guard let deltaPercent else {
            return periodLabel
        }
        let rounded = Int(deltaPercent.rounded())
        let sign = rounded > 0 ? "+" : ""
        return "\(sign)\(rounded)% \(periodLabel)"
    }

    private func metricCard(
        title: String,
        value: String,
        subtitle: String,
        icon: String,
        color: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
    }

    private var groupedHistorySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.string("Past Logs"))
                .font(.headline)

            if groupedLogsByDay.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary.opacity(0.5))

                    Text(L10n.string("No hydration logs recorded yet."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.secondaryAppBackground.opacity(0.6))
                )
            } else {
                ForEach(groupedLogsByDay, id: \.date) { group in
                    dayGroupCard(date: group.date, logs: group.logs)
                }
            }
        }
    }

    private func dayGroupCard(date: Date, logs: [WaterLog]) -> some View {
        let calendar = Calendar.current
        let dayTotal = logs.reduce(0.0) { $0 + $1.amountMl }
        let goalMet = HydrationCalculator.isGoalMet(totalMl: dayTotal, goalMl: dailyGoalMl)

        let titleString: String
        if calendar.isDateInToday(date) {
            titleString = L10n.string("Today")
        } else if calendar.isDateInYesterday(date) {
            titleString = L10n.string("Yesterday")
        } else {
            titleString = date.formatted(date: .abbreviated, time: .omitted)
        }

        return VStack(spacing: 0) {
            // Day Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleString)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(date.formatted(date: .complete, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    if goalMet {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    Text(HydrationVolumeFormatter.format(amountMl: dayTotal, preference: volumeUnitPreference))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(goalMet ? Color.green : Color.blue)
                }
            }
            .padding(14)
            .background(Color.tertiaryAppBackground)

            Divider()

            // Entries in this day
            VStack(spacing: 0) {
                ForEach(logs) { log in
                    HStack(spacing: 12) {
                        Button {
                            editingLog = log
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: log.containerIcon)
                                    .font(.system(size: 14))
                                    .foregroundStyle(log.containerColor)
                                    .frame(width: 24)

                                Text(log.localizedContainerName)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)

                                Spacer()

                                Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Text(HydrationVolumeFormatter.format(
                                    amountMl: log.amountMl,
                                    preference: volumeUnitPreference,
                                    signed: true
                                ))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(log.localizedContainerName), \(HydrationVolumeFormatter.format(amountMl: log.amountMl, preference: volumeUnitPreference, signed: true)), \(log.timestamp.formatted(date: .omitted, time: .shortened))")
                        .accessibilityHint(L10n.string("Double tap to edit entry"))

                        Button(role: .destructive) {
                            pendingDeleteLog = log
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.string("Delete log of \(HydrationVolumeFormatter.accessibleVolume(amountMl: log.amountMl, preference: volumeUnitPreference))"))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if log.id != logs.last?.id {
                        Divider()
                            .padding(.leading, 50)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
    }

    private func deleteLog(_ log: WaterLog) {
        withAnimation {
            try? hydrationService.deleteLog(log)
        }
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    return HistoryView()
        .modelContainer(container)
        .environmentObject(service)
}
