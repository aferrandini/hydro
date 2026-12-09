import SwiftUI
import SwiftData

/// Primary Apple Watch hydration dashboard with compact progress ring, undo pill, and dynamic quick-add containers.
struct WatchContentView: View {
    @EnvironmentObject private var hydrationService: HydrationService
    @AppStorage("dailyGoalMl") private var dailyGoalMl: Double = 2000.0

    @Query private var todayLogs: [WaterLog]

    @Query(
        filter: #Predicate<CustomContainer> { $0.isActive },
        sort: \CustomContainer.sortOrder,
        order: .forward
    )
    private var activeContainers: [CustomContainer]

    @State private var showingCustomSheet = false
    @State private var addFeedbackTrigger = 0
    @State private var undoFeedbackTrigger = 0

    init() {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        _todayLogs = Query(
            filter: #Predicate<WaterLog> { $0.timestamp >= startOfToday },
            sort: \WaterLog.timestamp,
            order: .reverse
        )
    }

    private var todayTotalMl: Double {
        HydrationCalculator.totalIntake(in: todayLogs)
    }

    private var clampedProgress: Double {
        HydrationCalculator.clampedProgress(totalMl: todayTotalMl, goalMl: dailyGoalMl)
    }

    private var percentage: Int {
        HydrationCalculator.percentage(totalMl: todayTotalMl, goalMl: dailyGoalMl)
    }

    private var isGoalMet: Bool {
        HydrationCalculator.isGoalMet(totalMl: todayTotalMl, goalMl: dailyGoalMl)
    }

    private var remainingMl: Double {
        HydrationCalculator.remainingMl(totalMl: todayTotalMl, goalMl: dailyGoalMl)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    progressGauge

                    if hydrationService.canUndoLastLog {
                        undoButton
                    }

                    if isGoalMet {
                        goalReachedBadge
                    } else {
                        remainingStatusBadge
                    }

                    quickAddButtons
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle(L10n.string("Hydro"))
            .sheet(isPresented: $showingCustomSheet) {
                WatchCustomIntakeView()
            }
            .sensoryFeedback(.success, trigger: addFeedbackTrigger)
            .sensoryFeedback(.warning, trigger: undoFeedbackTrigger)
            .onAppear {
                hydrationService.seedDefaultContainersIfNeeded()
            }
        }
    }

    private var progressGauge: some View {
        ZStack {
            Circle()
                .stroke(Color.cyan.opacity(0.2), style: StrokeStyle(lineWidth: 11, lineCap: .round))

            Circle()
                .trim(from: 0.0, to: CGFloat(clampedProgress))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: Color.hydroRingColors(isGoalReached: isGoalMet)),
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.5, dampingFraction: 0.75), value: clampedProgress)

            VStack(spacing: 1) {
                Image(systemName: isGoalMet ? "checkmark.seal.fill" : "drop.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isGoalMet ? Color.green : Color.cyan)

                Text("\(Int(todayTotalMl))")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())

                Text(L10n.string("/ \(Int(dailyGoalMl)) ml"))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)

                Text("\(percentage)%")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(isGoalMet ? Color.green : Color.cyan)
            }
        }
        .frame(width: 118, height: 118)
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("Daily hydration progress"))
        .accessibilityValue(L10n.string("\(Int(todayTotalMl)) of \(Int(dailyGoalMl)) milliliters, \(percentage) percent"))
    }

    private var undoButton: some View {
        Button {
            _ = try? hydrationService.undoLastLog()
            undoFeedbackTrigger += 1
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.caption2)
                if let amount = hydrationService.lastAddedAmountMl {
                    Text(L10n.string("Undo +\(Int(amount)) ml"))
                        .font(.caption2)
                        .fontWeight(.semibold)
                } else {
                    Text(L10n.string("Undo"))
                        .font(.caption2)
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
    }

    private var goalReachedBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "trophy.fill")
                .font(.caption2)
                .foregroundStyle(.yellow)
            Text(L10n.string("Goal Reached!"))
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(.green)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.green.opacity(0.18)))
    }

    private var remainingStatusBadge: some View {
        Text(L10n.string("\(Int(remainingMl.rounded())) ml left"))
            .font(.caption2.weight(.medium))
            .fontDesign(.rounded)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.secondary.opacity(0.14)))
    }

    private var quickAddButtons: some View {
        VStack(spacing: 6) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                if activeContainers.isEmpty {
                    presetButton(amountMl: 250, preset: .glass)
                    presetButton(amountMl: 500, preset: .bottle)
                    presetButton(amountMl: 750, preset: .flask)
                } else {
                    ForEach(activeContainers) { container in
                        containerButton(container)
                    }
                    if !activeContainers.contains(where: { Int($0.amountMl.rounded()) == 250 }) {
                        presetButton(amountMl: 250, preset: .glass)
                    }
                    if !activeContainers.contains(where: { Int($0.amountMl.rounded()) == 500 }) {
                        presetButton(amountMl: 500, preset: .bottle)
                    }
                }

                Button {
                    showingCustomSheet = true
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.cyan)
                        Text(L10n.string("Custom"))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.cyan)
            }
        }
    }

    private func containerButton(_ container: CustomContainer) -> some View {
        Button {
            addWater(
                amountMl: container.amountMl,
                containerType: container.persistenceKey,
                container: container
            )
        } label: {
            VStack(spacing: 2) {
                Image(systemName: container.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(container.swiftUIColor)
                Text("+\(Int(container.amountMl))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text(container.localizedName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(container.swiftUIColor)
        .accessibilityLabel(L10n.string("Add \(Int(container.amountMl)) milliliters, \(container.localizedName)"))
    }

    private func presetButton(amountMl: Double, preset: ContainerPreset) -> some View {
        Button {
            addWater(amountMl: amountMl, containerType: preset.rawValue, container: nil)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: preset.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.cyan)
                Text("+\(Int(amountMl))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text(preset.localizedName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .tint(.blue)
        .accessibilityLabel(L10n.string("Add \(Int(amountMl)) milliliters, \(preset.localizedName)"))
    }

    private func addWater(amountMl: Double, containerType: String, container: CustomContainer?) {
        _ = try? hydrationService.addLog(
            amountMl: amountMl,
            containerType: containerType,
            timestamp: .now,
            source: .watchQuickAdd,
            container: container
        )
        addFeedbackTrigger += 1
    }
}

#Preview {
    let container = try! HydroModelContainerFactory.makeContainer(inMemory: true)
    let service = HydrationService(modelContext: container.mainContext, watchSyncManager: nil)
    service.seedDefaultContainersIfNeeded()
    return WatchContentView()
        .modelContainer(container)
        .environmentObject(service)
}
