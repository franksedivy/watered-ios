import CoreData
import SwiftData
import SwiftUI
import WatchKit

// MARK: - History Refresh

/// Refreshes committed Watch history after local saves, cloud imports and activation.
struct WatchSyncedTodayView: View {
    let container: ModelContainer
    @Environment(\.scenePhase) private var scenePhase
    @State private var health = WatchHealthSession()
    @State private var showStorageError = false
    @State private var today = WatchTodayRefresh()
    @State private var complicationPublisher = WatchComplicationPublisher()

    var body: some View {
        Group {
            if let history = today.history {
                TimelineView(.everyMinute) { timeline in
                    WatchTodayView(snapshot: history.snapshot(at: timeline.date),
                        displayUnit: history.settings.displayUnit,
                        enabledDrinkIDs: history.settings.watchDrinkIDs,
                        showingSavedHistory: today.failedToRead,
                        drinks: history.drinks(on: timeline.date),
                        historyContainer: container, onRefresh: reload)
                }
            } else {
                ContentUnavailableView(
                    today.failedToRead ? "iCloud history unavailable" : "Waiting for iCloud history",
                    systemImage: today.failedToRead ? "icloud.slash" : "icloud.and.arrow.down"
                )
            }
        }
        .environment(health)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSCalendarDayChanged)) { _ in
            reload(.dayChange)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            health.setActive(phase == .active, history: container)
            if phase == .active { reload(.activation) }
        }
        .onChange(of: health.failed, initial: true) { _, failed in
            showStorageError = failed
        }
        .alert("Health storage unavailable", isPresented: $showStorageError) {
            Button("Try again") { health.retry(history: container) }
            Button("Close", role: .cancel) {}
        } message: {
            Text("Watered can still log drinks. Apple Health syncing needs attention.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .receive(on: RunLoop.main)) { notification in
                guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
                #if DEBUG
                CloudKitEventDiagnostics.observe(event)
                #endif
                guard event.type == .import, event.endDate != nil else { return }
                reload(.import)
            }
    }

    private func reload(_ trigger: WatchTodayRefresh.Trigger) {
        if trigger == .import { health.historyChanged(.importEnded) }
        if trigger == .localSave { health.historyChanged(.reconciliation) }
        today.reload(trigger, load: { try WatchTodayHistory.load(from: container) },
                     publish: { complicationPublisher.publish($0) })
    }
}

// MARK: - Today Overview

/// Shows committed history and keeps the Add draft separate until saving succeeds.
struct WatchTodayView: View {

    // MARK: - Environment

    /// System indication that the display is in a reduced-luminance state.
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    /// Scene lifecycle used to pause decorative presentation.
    @Environment(\.scenePhase) private var scenePhase
    /// Selected Dynamic Type category controlling scrolling and ruler visibility.
    @Environment(\.dynamicTypeSize) private var typeSize
    /// System contrast preference used by the custom controls and scale.
    @Environment(\.colorSchemeContrast) private var contrast
    /// System preference for opaque control backgrounds.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Goal font size scaled from 13 points relative to the body text style.
    @ScaledMetric(relativeTo: .body) private var goalFontSize = 13.0
    private static let catalogueResult = Result { try DrinkCatalogueLoader().load() }

    // MARK: - State

    @State private var failedToSave = false
    @State private var isAdding = false
    @State private var draft: WatchQuickLog
    @State private var page: Page = .overview
    /// Per-screen visual state shared by the water and text masks.
    @State private var liquidEffect = WatchLiquidEffect()
    @FocusState private var amountFocused: Bool

    // MARK: - Inputs

    private let snapshot: HydrationSnapshot
    private let showingSavedHistory: Bool
    private let displayUnit: LiquidUnit
    private let enabledDrinkIDs: Set<String>
    private let drinks: [DrinkEntry]
    @Environment(WatchHealthSession.self) private var health
    private let historyContainer: ModelContainer
    private let onRefresh: (WatchTodayRefresh.Trigger) -> Void

    // MARK: - Initialisation

    /// Presents the live overview and its read-only drinks page.
    ///
    /// - Parameters:
    ///   - snapshot: Committed totals for the day shown in the overview.
    ///   - displayUnit: Saved iPhone unit for drink labels and new drafts.
    ///   - enabledDrinkIDs: Catalogue choices captured when the next draft opens.
    ///   - showingSavedHistory: Whether a failed refresh left the last successful read on screen.
    ///   - drinks: Visible entries for the same day as the snapshot, newest first.
    ///   - historyContainer: Local replica that receives offline saves.
    ///   - onRefresh: Reloads committed history after a save or a complication link back to Today.
    init(snapshot: HydrationSnapshot, displayUnit: LiquidUnit,
         enabledDrinkIDs: Set<String> = ["still-water"], showingSavedHistory: Bool,
         drinks: [DrinkEntry], historyContainer: ModelContainer, onRefresh: @escaping (WatchTodayRefresh.Trigger) -> Void) {
        self.snapshot = snapshot
        self.showingSavedHistory = showingSavedHistory
        _draft = State(initialValue: WatchQuickLog(
            unit: displayUnit, enabledDrinkIDs: enabledDrinkIDs, catalogue: try? Self.catalogueResult.get()
        ))
        self.displayUnit = displayUnit
        self.enabledDrinkIDs = enabledDrinkIDs
        self.drinks = drinks
        self.historyContainer = historyContainer
        self.onRefresh = onRefresh
    }

    // MARK: - Presentation

    private enum Page: Hashable {
        case overview, drinks
    }

    private var presentation: WatchTodayPresentation {
        WatchTodayPresentation(snapshot: snapshot, displayUnit: displayUnit)
    }

    /// Whether the system requests stronger foreground/background contrast.
    private var increasedContrast: Bool { contrast == .increased }
    /// Whether custom controls must use solid fills for contrast or reduced transparency.
    private var opaqueControls: Bool { increasedContrast || reduceTransparency }

    /// Whether inactive or luminance-reduced presentation should suppress decorative water.
    private var dimmed: Bool { isLuminanceReduced || scenePhase != .active }

    // MARK: - Body

    /// Native navigation shell with page-specific actions beside the system clock.
    var body: some View {
        NavigationStack {
            pages
                .background {
                    if isAdding && !dimmed {
                        amountCrownInput
                    }
                }
                .onOpenURL { url in
                    guard WidgetRoute(url: url) == .today else { return }
                    if isAdding { wateredLog("Watch | Add Drink | cancelled") }
                    isAdding = false
                    page = .overview
                    onRefresh(.complication)
                }
                .toolbar {
                    if page == .drinks {
                        ToolbarItem(placement: .topBarLeading) {
                            Color.clear
                                .frame(width: 32, height: 32)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            if opaqueControls {
                                addButton(size: 32)
                                    .foregroundStyle(dimmed ? .white : .black)
                            } else {
                                Button(action: toggleAdd) { Image(systemName: "plus") }
                                    .accessibilityLabel("Add drink")
                                    .foregroundStyle(Color.primary)
                            }
                        }
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Digital Crown

    /// Keep Crown focus outside the vertical pager and the moving readouts.
    private var amountCrownInput: some View {
        Color.clear
            .focusable()
            .focused($amountFocused)
            .focusEffectDisabled()
            .digitalCrownRotation(
                detent: Binding(get: { Double(draft.amountIndex) },
                                set: { draft.amountIndex = Int($0.rounded()) }),
                from: 0, through: Double(draft.amounts.count - 1), by: 1,
                sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .task {
                await Task.yield()
                guard !Task.isCancelled else { return }
                amountFocused = true
            }
    }

    // MARK: - Pages and Layout

    private var pages: some View {
        TabView(selection: $page) {
            todayContent.tag(Page.overview)
            if !isAdding {
                WatchTodayDrinksView(drinks: drinks, displayUnit: displayUnit,
                                     history: historyContainer, catalogue: try? Self.catalogueResult.get())
                    .tag(Page.drinks)
            }
        }
        .tabViewStyle(.verticalPage)
    }

    /// Top-anchored summary, decorative ruler and water, with reserved bottom space for Add.
    private var todayContent: some View {
        GeometryReader { geometry in
            let numberSize = min(geometry.size.width * 0.30, 66)
            let readoutTravel = numberSize + goalFontSize + 8
            ZStack(alignment: .top) {
                background
                if !typeSize.isAccessibilitySize && !dimmed && (presentation.liquidFraction != nil || isAdding) {
                    ruler.watchLiquidText(liquidEffect).foregroundStyle(.black).accessibilityHidden(true)
                }
                ZStack(alignment: .top) {
                    WatchQuickLogView(catalogue: try? Self.catalogueResult.get(), draft: draft,
                                      liquidEffect: liquidEffect, numberSize: numberSize)
                        .onTapGesture { amountFocused = true }
                        .onChange(of: draft.selectedDrinkID) { _, _ in
                            if isAdding && !dimmed { amountFocused = true }
                        }
                        .offset(y: isAdding ? 0 : readoutTravel)
                        .opacity(isAdding ? 1 : 0)
                        .allowsHitTesting(isAdding)
                        .accessibilityHidden(!isAdding)
                    summaryContainer {
                        VStack(alignment: .trailing, spacing: 0) {
                            summaryReadout(numberSize: numberSize)
                                .padding(.horizontal, typeSize.isAccessibilitySize ? 0 : 8)
                            if showingSavedHistory {
                                Text("Showing saved history")
                                    .font(.footnote)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        // Anchor below the toolbar; larger goal text expands downwards.
                        .frame(maxWidth: .infinity, alignment: .topTrailing)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                        .foregroundStyle(dimmed ? .white : .black)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .opacity(isAdding ? 0 : 1)
                    // Let the percentage enter the visible area before it reaches full opacity.
                    .animation(isAdding || reduceMotion ? readoutAnimation : .easeInOut(duration: 0.26).delay(0.1),
                               value: isAdding)
                    .offset(y: isAdding ? -readoutTravel : 0)
                    .allowsHitTesting(!isAdding)
                    .accessibilityHidden(isAdding)
                }
                // Clip the vertical readout transition, but let neighbouring pills reach the bezel.
                .mask {
                    Rectangle().padding(.horizontal, -geometry.size.width)
                }
                .animation(readoutAnimation, value: isAdding)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                let diameter: CGFloat = 44
                ZStack {
                    addButton(size: diameter)
                        .foregroundStyle(dimmed ? .white : .black)
                    circleButton("checkmark", label: "Add drink", size: diameter, tint: .green, action: saveDrink)
                        .foregroundStyle(dimmed ? .white : .black)
                        .accessibilityIdentifier("watchSaveDrink")
                        .disabled(!isAdding || draft.savedEntry != nil)
                        .scaleEffect(isAdding ? 1 : 0.55)
                        .opacity(isAdding ? 1 : 0)
                        .offset(x: (geometry.size.width + diameter) / 4)
                        .allowsHitTesting(isAdding)
                        .accessibilityHidden(!isAdding)
                }
                .animation(readoutAnimation, value: isAdding)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .alert("Couldn’t save drink", isPresented: $failedToSave) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your drink and amount are still selected. Tap the tick to try again.")
        }
    }

    // MARK: - Summary Readout

    private var readoutAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.3)
    }

    private func summaryReadout(numberSize: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(presentation.progressText)
                .font(.system(size: numberSize, weight: .regular, design: .rounded))
                .minimumScaleFactor(0.45)
                .lineLimit(1)
            Text(presentation.goalText)
                .font(.system(size: goalFontSize))
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .watchLiquidText(liquidEffect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hydration: \(presentation.progressText). \(presentation.goalText)")
    }

    /// Keeps standard text top-aligned and allows accessibility-sized content to scroll.
    ///
    /// - Parameter content: Summary content to lay out.
    /// - Returns: The content directly, or a top-anchored vertical scroll view at accessibility sizes.
    @ViewBuilder
    private func summaryContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if typeSize.isAccessibilitySize {
            ScrollView(.vertical) { content() }
                .defaultScrollAnchor(.top)
        } else {
            content()
        }
    }

    // MARK: - Add Drink Actions

    /// Keep the overview mounted while switching between committed water and the Crown draft.
    private func toggleAdd() {
        page = .overview
        if !isAdding {
            draft = WatchQuickLog(
                unit: displayUnit, enabledDrinkIDs: enabledDrinkIDs, catalogue: try? Self.catalogueResult.get()
            )
            wateredLog("Watch | Add Drink | opened")
        } else {
            wateredLog("Watch | Add Drink | cancelled")
        }
        isAdding.toggle()
    }

    /// Only a local commit ends Add and triggers feedback. A failure leaves the draft ready to retry offline.
    private func saveDrink() {
        #if DEBUG
        DebugDrinkTiming.begin()
        defer { DebugDrinkTiming.end() }
        #endif
        guard isAdding else { return }
        do {
            guard try draft.save(catalogue: { try Self.catalogueResult.get() },
                                 persist: { try health.save($0, history: historyContainer) }) else { return }
            isAdding = false
            onRefresh(.localSave)
            WKInterfaceDevice.current().play(.success)
        } catch {
            failedToSave = true
        }
    }

    // MARK: - Controls

    private func addButton(size: CGFloat) -> some View {
        circleButton("plus", label: isAdding ? "Cancel" : "Add drink", size: size,
                     tint: isAdding ? .red : nil, rotated: isAdding, action: toggleAdd)
    }

    /// Shared glass, submerged icon mask and opaque accessibility fallback.
    ///
    /// - Parameters:
    ///   - symbol: SF Symbol shown inside the button.
    ///   - label: VoiceOver action name for the current state.
    ///   - size: Visible diameter in points. The hit area is at least 44 points.
    ///   - tint: Optional control colour, such as red for cancellation.
    ///   - rotated: Turns the plus into a close symbol while Add is open.
    ///   - action: Runs when the control is activated.
    private func circleButton(_ symbol: String, label: String, size: CGFloat, tint: Color?,
                              rotated: Bool = false, action: @escaping () -> Void) -> some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .rotationEffect(.degrees(rotated ? 45 : 0))
            .animation(readoutAnimation, value: rotated)

        return Group {
            if opaqueControls {
                Button(action: action) {
                    icon
                        .frame(width: size, height: size)
                        .background(dimmed ? Color.black : (tint ?? .white), in: Circle())
                        .overlay(Circle().stroke(
                            increasedContrast ? (dimmed ? Color.white : Color.black) : Color.white.opacity(0.9),
                            lineWidth: increasedContrast ? 2 : 1
                        ))
                }
                .buttonStyle(.plain)
            } else {
                Button(action: action) {
                    icon.watchLiquidText(liquidEffect)
                }
                .buttonStyle(.glass(.regular.tint(tint)))
                .buttonBorderShape(.circle)
                .frame(width: size, height: size)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(label)
    }

    // MARK: - Liquid Surface and Ruler

    /// Full-screen water decoration; unknown hydration omits water and inactive display uses black.
    private var background: some View {
        WatchLiquidBackground(fraction: isAdding ? draft.fillFraction : presentation.liquidFraction, dimmed: dimmed,
                              adding: isAdding, visible: page == .overview,
                              input: TodayWaterInput(progress: presentation.liquidFraction, ids: drinks.map(\.id)),
                              effect: liquidEffect)
    }

    /// Decorative leading-edge marks following system corner geometry and the shared text mask.
    private var ruler: some View {
        ZStack {
            rulerMarks(presentation.scaleTicks).opacity(isAdding ? 0 : 1)
            rulerMarks(draft.scaleTicks, showLabels: false).opacity(isAdding ? 1 : 0)
        }
        .animation(readoutAnimation, value: isAdding)
    }

    /// Draws the scale for the overview or the current draft.
    ///
    /// - Parameters:
    ///   - ticks: Positions and optional labels relative to the full height.
    ///   - showLabels: Whether to show text beside the marks. Add uses marks alone.
    private func rulerMarks(_ ticks: [WatchTodayPresentation.Tick], showLabels: Bool = true) -> some View {
        // Keep each rim intersection level with the corresponding liquid volume.
        GeometryReader { proxy in
            ForEach(ticks) { tick in
                let mark = WatchScaleTickGeometry(
                    size: proxy.size,
                    cornerRadii: proxy.concentricCornerRadii,
                    fraction: tick.fraction,
                    length: tick.label != nil ? 10 : 6
                )
                Path { path in
                    path.move(to: mark.start)
                    path.addLine(to: mark.end)
                }
                .stroke(style: StrokeStyle(lineWidth: 1, lineCap: .round))

                if showLabels, let label = tick.label, tick.fraction < 0.9 {
                    Text(label)
                        .font(.system(size: 10))
                        .frame(width: 48, alignment: .leading)
                        .position(x: mark.end.x + 28, y: mark.start.y)
                }
            }
        }
        .ignoresSafeArea()
    }

}

// MARK: - Today’s Drinks

/// The second Today page scrolls long histories with the same Digital Crown gesture.
private struct WatchTodayDrinksView: View {
    @ScaledMetric(relativeTo: .caption2) private var footerSize: CGFloat = 10
    let drinks: [DrinkEntry]
    let displayUnit: LiquidUnit
    let history: ModelContainer
    /// Only the icon uses current catalogue data. Saved names and amounts survive a missing definition.
    let catalogue: DrinkCatalogue?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text("Today’s Drinks")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                NavigationLink {
                    WatchHealthView(history: history)
                } label: {
                    Label("Apple Health", systemImage: "heart.fill")
                }
                .buttonStyle(.bordered)
                #if DEBUG
                TodayRendererPicker()
                NavigationLink("Health test") {
                    WatchHealthProbeView()
                }
                .buttonStyle(.bordered)
                #endif
                if drinks.isEmpty {
                    Text("No drinks to show")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(drinks) { drink in
                        let category = catalogue?.drink(withID: drink.drinkID)?.categoryID
                        let tint = DrinkCategoryIcon.tint(for: category)
                        HStack(alignment: .top, spacing: 8) {
                            DrinkCategoryIcon(categoryID: category)
                                .foregroundStyle(tint)
                                .frame(width: 28, height: 28)
                                .background(tint.opacity(0.16), in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(drink.displayName)
                                    .font(.headline)
                                Text(VolumeFormatter().string(from: drink.amount.volume, displayedAs: displayUnit))
                                Text(drink.loggedAt, style: .time)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote)
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityElement(children: .combine)
                    }
                }
                Divider()
                Text(installedVersion)
                    .font(.system(size: footerSize))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        }
    }

    private var installedVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        return "Version \(version) (build \(build))"
    }
}

// MARK: - Ruler Geometry

/// Uses the container's resolved corners; absent corner information leaves a straight scale.
private struct WatchScaleTickGeometry {
    /// Rim intersection at the tick’s hydration height, in container points.
    let start: CGPoint
    /// Inner endpoint directed toward the local corner centre, in container points.
    let end: CGPoint

    /// Computes a rim-aligned tick without a device-specific corner table.
    ///
    /// Missing or zero corner radii produce a horizontal mark; supplied radii clamp to
    /// half the smaller container dimension.
    ///
    /// - Parameters:
    ///   - size: Full-screen ruler container dimensions in points.
    ///   - cornerRadii: Resolved system corners, or nil when unavailable.
    ///   - fraction: Tick position within 0–1, measured upward from the bottom.
    ///   - length: Nonnegative inward mark length in points.
    init(size: CGSize, cornerRadii: RectangleCornerRadii?, fraction: Double, length: CGFloat) {
        let y = size.height * (1 - fraction)
        let suppliedRadius = y < size.height / 2
            ? cornerRadii?.topLeading : cornerRadii?.bottomLeading
        let radius = min(max(suppliedRadius ?? 0, 0), min(size.width, size.height) / 2)
        guard radius > 0 else {
            start = CGPoint(x: 0, y: y)
            end = CGPoint(x: length, y: y)
            return
        }
        let centerY = min(max(y, radius), size.height - radius)
        let vertical = centerY - y
        let horizontal = sqrt(max(0, radius * radius - vertical * vertical))
        start = CGPoint(x: radius - horizontal, y: y)
        end = CGPoint(
            x: start.x + length * horizontal / radius,
            y: start.y + length * vertical / radius
        )
    }
}
