import SwiftUI

/// Interactive monthly hydration calendar distinguishing Goal Met, Below Goal, and No Data days
/// with explicit non-color indicators and tap-to-inspect day summaries.
struct HistoryCalendarCard: View {
    let logs: [HydrationLogSample]
    let dailyGoalMl: Double
    var referenceDate: Date = .now

    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue
    @State private var displayedMonth: Date
    @State private var selectedDate: Date?

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)

    init(logs: [HydrationLogSample], dailyGoalMl: Double, referenceDate: Date = .now) {
        self.logs = logs
        self.dailyGoalMl = dailyGoalMl
        self.referenceDate = referenceDate
        let cal = Calendar.current
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: referenceDate)) ?? cal.startOfDay(for: referenceDate)
        _displayedMonth = State(initialValue: monthStart)
        _selectedDate = State(initialValue: cal.startOfDay(for: referenceDate))
    }

    private var weekdayHeaders: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let shift = max(0, min(6, calendar.firstWeekday - 1))
        return Array(symbols[shift...]) + Array(symbols[..<shift])
    }

    private var cells: [CalendarDayCell] {
        StatisticsEngine.calendarMonthGrid(
            for: displayedMonth,
            logs: logs,
            dailyGoalMl: dailyGoalMl,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    private var canGoForward: Bool {
        guard let currentMonthStart = calendar.date(
            from: calendar.dateComponents([.year, .month], from: referenceDate)
        ) else {
            return false
        }
        return displayedMonth < currentMonthStart
    }

    private var selectedCell: CalendarDayCell? {
        guard let selectedDate else { return nil }
        return cells.first { $0.isCurrentMonth && calendar.isDate($0.date, inSameDayAs: selectedDate) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Month Header & Navigation
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("Monthly Calendar"))
                        .font(.headline)

                    Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(.none)
                }

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        shiftMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("Previous month"))

                    Button {
                        shiftMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .foregroundStyle(canGoForward ? Color.primary : Color.secondary.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGoForward)
                    .accessibilityLabel(L10n.string("Next month"))
                }
            }

            // Localized Weekday Column Headers
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 2)
                }

                // Day Cells
                ForEach(cells) { cell in
                    dayCellView(cell)
                }
            }

            // Selected Day Detail Pill
            if let selectedCell {
                selectedDetailPill(for: selectedCell)
            }

            // Accessible Legend (Icon + Color + Text)
            HStack(spacing: 14) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                    Text(DayCompletionStatus.goalMet.localizedTitle)
                }

                HStack(spacing: 4) {
                    Image(systemName: "drop.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.hydroBlue)
                    Text(DayCompletionStatus.belowGoal.localizedTitle)
                }

                HStack(spacing: 4) {
                    Image(systemName: "minus")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(DayCompletionStatus.noData.localizedTitle)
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
    private func dayCellView(_ cell: CalendarDayCell) -> some View {
        let isSelected = selectedDate.map { calendar.isDate($0, inSameDayAs: cell.date) } ?? false

        if cell.isCurrentMonth {
            Button {
                selectedDate = cell.date
            } label: {
                VStack(spacing: 3) {
                    Text("\(cell.dayNumber)")
                        .font(.caption.weight(cell.isToday || isSelected ? .bold : .medium))
                        .fontDesign(.rounded)
                        .foregroundStyle(cellTextColor(for: cell))

                    statusMarker(for: cell.status)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(cellBackgroundColor(for: cell.status))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isSelected
                                ? Color.hydroBlue
                                : (cell.isToday ? Color.primary.opacity(0.4) : Color.clear),
                            lineWidth: isSelected ? 2 : 1.2
                        )
                )
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cell.date.formatted(date: .abbreviated, time: .omitted))
            .accessibilityValue(
                cell.status == .noData
                    ? DayCompletionStatus.noData.localizedTitle
                    : "\(cell.status.localizedTitle), \(HydrationVolumeFormatter.accessibleVolume(amountMl: cell.totalMl, preference: volumeUnitPreference))"
            )
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            VStack(spacing: 3) {
                Text("\(cell.dayNumber)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Color.clear
                    .frame(height: 10)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func statusMarker(for status: DayCompletionStatus) -> some View {
        switch status {
        case .goalMet:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.green)
        case .belowGoal:
            Image(systemName: "drop.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color.hydroBlue)
        case .noData:
            Image(systemName: "minus")
                .font(.system(size: 8))
                .foregroundStyle(.tertiary)
        }
    }

    private func cellTextColor(for cell: CalendarDayCell) -> Color {
        switch cell.status {
        case .goalMet:
            return .primary
        case .belowGoal:
            return .primary
        case .noData:
            return .secondary
        }
    }

    private func cellBackgroundColor(for status: DayCompletionStatus) -> Color {
        switch status {
        case .goalMet:
            return Color.green.opacity(0.14)
        case .belowGoal:
            return Color.hydroBlue.opacity(0.11)
        case .noData:
            return Color.tertiaryAppBackground.opacity(0.65)
        }
    }

    private func selectedDetailPill(for cell: CalendarDayCell) -> some View {
        HStack(spacing: 10) {
            statusMarker(for: cell.status)

            VStack(alignment: .leading, spacing: 2) {
                Text(cell.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(cell.status.localizedTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if cell.logCount > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HydrationVolumeFormatter.format(amountMl: cell.totalMl, preference: volumeUnitPreference))
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(cell.status == .goalMet ? Color.green : Color.hydroBlue)

                    Text(L10n.string("\(cell.logCount) entries"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L10n.string("No entries"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.tertiaryAppBackground)
        )
        .accessibilityElement(children: .combine)
    }

    private func shiftMonth(by offset: Int) {
        guard let nextMonth = calendar.date(byAdding: .month, value: offset, to: displayedMonth) else {
            return
        }
        displayedMonth = nextMonth
        selectedDate = nextMonth
    }
}

#Preview {
    let now = Date.now
    let cal = Calendar.current
    let samples = (0..<12).map { offset in
        HydrationLogSample(
            timestamp: cal.date(byAdding: .day, value: -offset, to: now) ?? now,
            amountMl: offset.isMultiple(of: 2) ? 2100 : 1200
        )
    }
    return HistoryCalendarCard(logs: samples, dailyGoalMl: 2000, referenceDate: now)
        .padding()
}
