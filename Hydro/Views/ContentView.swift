import SwiftUI
import SwiftData

/// Main dashboard view displaying daily hydration progress, local intelligence pace insight, quick-add buttons, undo banner, and today's log list.
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var hydrationService: HydrationService
    @EnvironmentObject private var adaptiveGoalCoordinator: AdaptiveGoalCoordinator
    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0
    @AppStorage(HydroWidgetStore.preferredVolumeUnitKey) private var preferredVolumeUnitRaw: String = VolumeUnitPreference.automatic.rawValue
    @AppStorage("reminderStartHour") private var reminderStartHour: Int = ReminderScheduler.defaultStartHour
    @AppStorage("reminderEndHour") private var reminderEndHour: Int = ReminderScheduler.defaultEndHour
    @AppStorage("smartInsightsEnabled") private var smartInsightsEnabled: Bool = true

    @Query private var recentLogs: [WaterLog]

    @Query(
        filter: #Predicate<CustomContainer> { $0.isActive },
        sort: \CustomContainer.sortOrder,
        order: .forward
    )
    private var activeContainers: [CustomContainer]

    @State private var showingCustomSheet = false
    @State private var editingLog: WaterLog?
    @State private var pendingDeleteLog: WaterLog?
    @State private var addFeedbackTrigger = 0
    @State private var undoFeedbackTrigger = 0

    init() {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: .now)
        let lookbackStart = calendar.date(byAdding: .day, value: -60, to: todayStart) ?? todayStart
        _recentLogs = Query(
            filter: #Predicate<WaterLog> { $0.timestamp >= lookbackStart },
            sort: \WaterLog.timestamp,
            order: .reverse
        )
    }

    // MARK: - Computed Properties

    private var volumeUnitPreference: VolumeUnitPreference {
        VolumeUnitPreference(rawValue: preferredVolumeUnitRaw) ?? .automatic
    }

    private var filteredTodayLogs: [WaterLog] {
        let calendar = Calendar.current
        return recentLogs.filter { calendar.isDateInToday($0.timestamp) }
    }

    private var todayTotalMl: Double {
        HydrationCalculator.totalIntake(in: filteredTodayLogs)
    }

    private var effectiveGoalMl: Double {
        adaptiveGoalCoordinator.evaluation.effectiveGoalMl
    }

    private var isGoalMet: Bool {
        HydrationCalculator.isGoalMet(totalMl: todayTotalMl, goalMl: effectiveGoalMl)
    }

    private var recentSamples: [HydrationLogSample] {
        recentLogs.map(HydrationLogSample.init(from:))
    }

    private var todaySamples: [HydrationLogSample] {
        filteredTodayLogs.map(HydrationLogSample.init(from:))
    }

    private var paceEvaluation: PaceEvaluation {
        HydrationPaceEngine.evaluate(
            logs: recentSamples,
            dailyGoalMl: effectiveGoalMl,
            startHour: reminderStartHour,
            endHour: reminderEndHour,
            now: .now
        )
    }

    private var habitProfile: HabitProfile {
        HabitLearningEngine.analyze(logs: recentSamples, referenceDate: .now)
    }

    private var goalPrediction: GoalPrediction {
        GoalPredictionEngine.predict(
            remainingMl: HydrationCalculator.remainingMl(totalMl: todayTotalMl, goalMl: effectiveGoalMl),
            todayLogs: todaySamples,
            habitProfile: habitProfile,
            paceEvaluation: paceEvaluation,
            now: .now
        )
    }

    private var quickAddColumns: [GridItem] {
        let count = activeContainers.isEmpty ? 3 : (activeContainers.count == 4 ? 2 : min(3, max(1, activeContainers.count)))
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private var toolbarPlacement: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .primaryAction
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // Header Date & Subtitle
                    headerSection

                    // Progress Ring Display
                    ProgressRingView(
                        currentMl: todayTotalMl,
                        targetMl: effectiveGoalMl,
                        ringSize: 220,
                        lineWidth: 22
                    )
                    .padding(.top, 4)

                    // Non-intrusive Undo Banner
                    if hydrationService.canUndoLastLog {
                        undoBanner
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    // Celebration Badge (when goal is met)
                    if isGoalMet {
                        celebrationBanner
                            .transition(.asymmetric(
                                insertion: .scale.combined(with: .opacity),
                                removal: .opacity
                            ))
                    }

                    // Local Hydration Pace & Goal Prediction Insight
                    if smartInsightsEnabled {
                        HydrationInsightCard(
                            pace: paceEvaluation,
                            prediction: goalPrediction,
                            lastIntakeDate: filteredTodayLogs.first?.timestamp,
                            now: .now,
                            adaptiveEvaluation: adaptiveGoalCoordinator.evaluation,
                            onApplyAdaptiveGoal: {
                                adaptiveGoalCoordinator.applySuggestedAdjustmentToday()
                            },
                            onDismissAdaptiveGoal: {
                                adaptiveGoalCoordinator.dismissSuggestedAdjustmentToday()
                            },
                            onResetAdaptiveGoal: {
                                adaptiveGoalCoordinator.resetTodayAdjustment()
                            }
                        )
                    }

                    // Quick-Add Buttons Grid
                    quickAddSection

                    // Today's Activity Log List
                    todayLogsSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
                .animation(.easeInOut(duration: 0.2), value: hydrationService.canUndoLastLog)
            }
            .navigationTitle(L10n.string("Hydro"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar {
                ToolbarItem(placement: toolbarPlacement) {
                    Button {
                        showingCustomSheet = true
                    } label: {
                        Label(L10n.string("Custom Log"), systemImage: "plus.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.blue)
                    }
                }
            }
            .sheet(isPresented: $showingCustomSheet) {
                CustomIntakeSheet()
            }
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
            .sensoryFeedback(.impact(weight: .medium), trigger: addFeedbackTrigger)
            .sensoryFeedback(.warning, trigger: undoFeedbackTrigger)
            .onAppear {
                hydrationService.seedDefaultContainersIfNeeded()
                hydrationService.refreshWidgetSnapshot(dailyGoalMl: effectiveGoalMl, forceReload: false)
            }
            .onChange(of: todayTotalMl) { _, _ in
                hydrationService.refreshWidgetSnapshot(dailyGoalMl: effectiveGoalMl, forceReload: true)
            }
            .onChange(of: dailyGoalMl) { _, _ in
                adaptiveGoalCoordinator.recomputeForBaseGoalChange()
                hydrationService.refreshWidgetSnapshot(dailyGoalMl: effectiveGoalMl, forceReload: true)
            }
            .onChange(of: effectiveGoalMl) { _, newGoal in
                hydrationService.refreshWidgetSnapshot(dailyGoalMl: newGoal, forceReload: true)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    hydrationService.refreshWidgetSnapshot(dailyGoalMl: effectiveGoalMl, forceReload: false)
                }
            }
        }
    }

    // MARK: - Subviews

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month().day()))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(statusHeadline)
                    .font(.headline)
                    .foregroundStyle(.primary)
            }

            Spacer()
        }
    }

    private var statusHeadline: String {
        if isGoalMet {
            return L10n.string("Hydration target completed! 🌟")
        } else if todayTotalMl == 0 {
            return L10n.string("Start your day with a glass of water.")
        } else {
            let percent = HydrationCalculator.percentage(totalMl: todayTotalMl, goalMl: effectiveGoalMl)
            return L10n.string("\(percent)% of your daily goal achieved")
        }
    }

    private var undoBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.hydroBlue)

            if let amount = hydrationService.lastAddedAmountMl,
               let name = hydrationService.lastAddedContainerName {
                let amountText = HydrationVolumeFormatter.format(amountMl: amount, preference: volumeUnitPreference)
                Text(L10n.string("Added \(amountText) · \(name)"))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                performUndo()
            } label: {
                Text(L10n.string("Undo"))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.hydroBlue)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                hydrationService.dismissUndo()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("Dismiss"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.hydroBlue.opacity(0.18), lineWidth: 1)
        )
    }

    private var celebrationBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 26))
                .foregroundStyle(.yellow)
                .symbolEffect(.bounce, value: isGoalMet)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("Daily Goal Achieved! 🎉"))
                    .font(.headline)
                    .foregroundStyle(.white)

                let totalText = HydrationVolumeFormatter.format(amountMl: todayTotalMl, preference: volumeUnitPreference)
                Text(L10n.string("You've logged \(totalText) today. Great job staying hydrated!"))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.green, Color.mint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .shadow(color: Color.green.opacity(0.3), radius: 8, x: 0, y: 4)
            )
            .accessibilityElement(children: .combine)
        }

    private var quickAddSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(L10n.string("Quick Log"))
                    .font(.headline)

                Spacer()

                NavigationLink {
                    ContainersManagementView()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "cup.and.saucer")
                        Text(L10n.string("Containers"))
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(L10n.string("Manage custom hydration containers"))

                Button {
                    showingCustomSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                        Text(L10n.string("Custom"))
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.blue)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(L10n.string("Log a custom water amount and container"))
            }

            LazyVGrid(columns: quickAddColumns, spacing: 12) {
                if activeContainers.isEmpty {
                    QuickAddButton(
                        amountMl: 250,
                        label: ContainerPreset.glass.localizedName,
                        iconName: "drop.fill",
                        tintColor: .hydroCyan
                    ) {
                        addWater(amountMl: 250, containerType: ContainerPreset.glass.rawValue, container: nil)
                    }

                    QuickAddButton(
                        amountMl: 500,
                        label: ContainerPreset.bottle.localizedName,
                        iconName: "waterbottle.fill",
                        tintColor: .hydroBlue
                    ) {
                        addWater(amountMl: 500, containerType: ContainerPreset.bottle.rawValue, container: nil)
                    }

                    QuickAddButton(
                        amountMl: 750,
                        label: ContainerPreset.flask.localizedName,
                        iconName: "flask.fill",
                        tintColor: .hydroTeal
                    ) {
                        addWater(amountMl: 750, containerType: ContainerPreset.flask.rawValue, container: nil)
                    }
                } else {
                    ForEach(activeContainers) { container in
                        QuickAddButton(
                            amountMl: container.amountMl,
                            label: container.localizedName,
                            iconName: container.icon,
                            tintColor: container.swiftUIColor
                        ) {
                            addWater(
                                amountMl: container.amountMl,
                                containerType: container.persistenceKey,
                                container: container
                            )
                        }
                    }
                }
            }
        }
    }

    private var todayLogsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.string("Today's Logs"))
                    .font(.headline)

                Spacer()

                if !filteredTodayLogs.isEmpty {
                    let entriesLabel = L10n.string("\(filteredTodayLogs.count) entries")
                    let totalLabel = HydrationVolumeFormatter.format(amountMl: todayTotalMl, preference: volumeUnitPreference)
                    Text("\(entriesLabel) · \(totalLabel)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if filteredTodayLogs.isEmpty {
                emptyLogsPlaceholder
            } else {
                VStack(spacing: 8) {
                    ForEach(filteredTodayLogs) { log in
                        logRow(for: log)
                    }
                }
            }
        }
    }

    private func logRow(for log: WaterLog) -> some View {
        HStack(spacing: 14) {
            Button {
                editingLog = log
            } label: {
                HStack(spacing: 14) {
                    // Container Icon Badge
                    ZStack {
                        Circle()
                            .fill(log.containerColor.opacity(0.14))
                            .frame(width: 40, height: 40)

                        Image(systemName: log.containerIcon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(log.containerColor)
                    }

                    // Info
                    VStack(alignment: .leading, spacing: 2) {
                        Text(log.localizedContainerName)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.primary)

                        Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    // Amount pill
                    let signedAmount = HydrationVolumeFormatter.format(
                        amountMl: log.amountMl,
                        preference: volumeUnitPreference,
                        signed: true
                    )
                    Text(signedAmount)
                        .font(.subheadline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(log.containerColor)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(log.localizedContainerName), \(HydrationVolumeFormatter.format(amountMl: log.amountMl, preference: volumeUnitPreference, signed: true)), \(log.timestamp.formatted(date: .omitted, time: .shortened))")
            .accessibilityHint(L10n.string("Double tap to edit entry"))

            // Confirmed delete button
            Button(role: .destructive) {
                pendingDeleteLog = log
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("Delete log of \(HydrationVolumeFormatter.accessibleVolume(amountMl: log.amountMl, preference: volumeUnitPreference))"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.secondaryAppBackground)
        )
    }

    private var emptyLogsPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "drop")
                .font(.system(size: 36))
                .foregroundStyle(.secondary.opacity(0.5))

            Text(L10n.string("No intake logged yet today"))
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)

            let preset1 = HydrationVolumeFormatter.format(amountMl: 250, preference: volumeUnitPreference, signed: true)
            let preset2 = HydrationVolumeFormatter.format(amountMl: 500, preference: volumeUnitPreference, signed: true)
            let preset3 = HydrationVolumeFormatter.format(amountMl: 750, preference: volumeUnitPreference, signed: true)
            Text(L10n.string("Tap \(preset1), \(preset2), or \(preset3) to record your water intake."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondaryAppBackground.opacity(0.6))
        )
    }

    // MARK: - Actions

    private func addWater(amountMl: Double, containerType: String, container: CustomContainer?) {
        _ = try? hydrationService.addLog(
            amountMl: amountMl,
            containerType: containerType,
            timestamp: .now,
            source: .iosQuickAdd,
            container: container
        )
        addFeedbackTrigger += 1
    }

    private func performUndo() {
        withAnimation {
            _ = try? hydrationService.undoLastLog()
        }
        undoFeedbackTrigger += 1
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
    service.seedDefaultContainersIfNeeded()
    return ContentView()
        .modelContainer(container)
        .environmentObject(service)
        .environmentObject(AdaptiveGoalCoordinator.shared)
}
