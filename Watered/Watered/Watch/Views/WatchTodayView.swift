import CoreData
import SwiftData
import SwiftUI
import WatchKit

/// Refreshes committed Watch history after local saves, cloud imports and activation.
struct WatchSyncedTodayView: View {
    let container: ModelContainer
    @Environment(\.scenePhase) private var scenePhase
    @State private var history: WatchTodayHistory?
    @State private var failedToRead = false
    @State private var complicationPublisher = WatchComplicationPublisher()

    var body: some View {
        Group {
            if let history {
                TimelineView(.everyMinute) { timeline in
                    WatchTodayView(snapshot: history.snapshot(at: timeline.date),
                        displayUnit: history.settings.displayUnit,
                        enabledDrinkIDs: history.settings.watchDrinkIDs,
                        showingSavedHistory: failedToRead,
                        drinks: history.drinks(on: timeline.date),
                        historyContainer: container, onSave: reload)
                }
            } else {
                ContentUnavailableView(
                    failedToRead ? "iCloud history unavailable" : "Waiting for iCloud history",
                    systemImage: failedToRead ? "icloud.slash" : "icloud.and.arrow.down"
                )
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSCalendarDayChanged)) { _ in
            reload()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .receive(on: RunLoop.main)) { notification in
                guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event, event.type == .import,
                    event.endDate != nil else { return }
                reload()
            }
    }

    private func reload() {
        do {
            history = try WatchTodayHistory.load(from: container)
            failedToRead = false
            if let history { complicationPublisher.publish(history) }
        } catch {
            failedToRead = true
            wateredLog("Watch shared history could not be read.")
        }
    }
}

/// Watch Today layout shared by saved history and sample review mode.
struct WatchTodayView: View {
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
    /// Current named synthetic state for this review session.
    @State private var sample: WatchTodaySample = .partial
    /// Session-only stand-in for the intended iPhone display preference.
    @State private var displayUnit: LiquidUnit
    /// Currently presented temporary sheet, or nil on Today.
    @State private var route: Route?
    private static let catalogueResult = Result { try DrinkCatalogueLoader().load() }
    @State private var failedToSave = false
    @State private var isAdding = false
    @State private var draft: WatchQuickLog
    @State private var page: Page = .overview
    /// Unpersisted hydration fraction adjusted with the Crown.
    @State private var crownProgress: Double
    /// Whether Crown input replaces the named fixture for presentation.
    @State private var hasCrownOverride = false
    /// Per-screen visual state shared by the water and text masks.
    @State private var liquidEffect = WatchLiquidEffect()
    /// Focus ownership for sample Crown adjustments.
    @FocusState private var isCrownFocused: Bool
    @FocusState private var amountFocused: Bool

    private let syncedSnapshot: HydrationSnapshot?
    private let showingSavedHistory: Bool
    private let syncedDisplayUnit: LiquidUnit?
    private let enabledDrinkIDs: Set<String>
    private let drinks: [DrinkEntry]
    private let historyContainer: ModelContainer?
    private let onSave: () -> Void

    /// Initializes session-only review state.
    ///
    /// - Parameters:
    ///   - sample: Initial synthetic hydration state; defaults to Partial.
    ///   - displayUnit: Initial sample iPhone unit; defaults to millilitres.
    init(sample: WatchTodaySample = .partial, displayUnit: LiquidUnit = .milliliters) {
        syncedSnapshot = nil
        showingSavedHistory = false
        _draft = State(initialValue: WatchQuickLog(unit: displayUnit))
        syncedDisplayUnit = nil
        enabledDrinkIDs = ["still-water"]
        drinks = []
        historyContainer = nil
        onSave = {}
        _sample = State(initialValue: sample)
        _displayUnit = State(initialValue: displayUnit)
        _crownProgress = State(initialValue: max(0, sample.snapshot.hydrationProgress ?? 0))
    }

    /// Presents the live overview and its read-only drinks page.
    init(snapshot: HydrationSnapshot, displayUnit: LiquidUnit,
         enabledDrinkIDs: Set<String> = ["still-water"], showingSavedHistory: Bool,
         drinks: [DrinkEntry], historyContainer: ModelContainer, onSave: @escaping () -> Void) {
        syncedSnapshot = snapshot
        self.showingSavedHistory = showingSavedHistory
        _displayUnit = State(initialValue: .milliliters)
        _crownProgress = State(initialValue: 0)
        _draft = State(initialValue: WatchQuickLog(unit: displayUnit, enabledDrinkIDs: enabledDrinkIDs))
        syncedDisplayUnit = displayUnit
        self.enabledDrinkIDs = enabledDrinkIDs
        self.drinks = drinks
        self.historyContainer = historyContainer
        self.onSave = onSave
    }

    private var isSample: Bool { syncedSnapshot == nil }

    private enum Page: Hashable {
        case overview, drinks
    }

    /// Logging and sample-review sheet destinations.
    private enum Route: String, Identifiable {
        /// Still-water logging and the sample review menu.
        case add, menu
        /// Stable sheet identity for SwiftUI presentation.
        var id: String { rawValue }
    }

    /// Derived values from the named fixture or the current Crown override.
    private var presentation: WatchTodayPresentation {
        WatchTodayPresentation(snapshot: syncedSnapshot ?? (hasCrownOverride
            ? WatchTodaySample.snapshot(progress: crownProgress)
            : sample.snapshot), displayUnit: syncedDisplayUnit ?? displayUnit)
    }
    /// Session-only progress binding clamped to 0–150%; writes activate the Crown override.
    private var sampleProgress: Binding<Double> {
        Binding(
            get: { crownProgress },
            set: { value in
                crownProgress = min(max(value, 0), 1.5)
                hasCrownOverride = true
            }
        )
    }

    /// Crown travel multiplier, independent of hydration range and VoiceOver step.
    private let crownTravelScale = 1.5
    /// Scaled Crown travel mapped back to the hydration fraction without persisting changes.
    private var crownInput: Binding<Double> {
        Binding(
            get: { crownProgress * crownTravelScale },
            set: { sampleProgress.wrappedValue = $0 / crownTravelScale }
        )
    }

    /// Whether the system requests stronger foreground/background contrast.
    private var increasedContrast: Bool { contrast == .increased }
    /// Whether custom controls must use solid fills for contrast or reduced transparency.
    private var opaqueControls: Bool { increasedContrast || reduceTransparency }

    /// Whether inactive or luminance-reduced presentation should suppress decorative water.
    private var dimmed: Bool { isLuminanceReduced || scenePhase != .active }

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
                    route = nil
                    isAdding = false
                    page = .overview
                    onSave()
                }
                .toolbar {
                    if isSample || page == .drinks {
                        ToolbarItem(placement: .topBarLeading) {
                            Color.clear
                                .frame(width: 32, height: 32)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            let destination: Route = isSample ? .menu : .add
                            let symbol = isSample ? "list.bullet" : "plus"
                            let label = isSample ? "Main menu" : "Add drink"
                            if opaqueControls {
                                circleButton(symbol, label: label, route: destination, size: 32)
                                    .foregroundStyle(dimmed ? .white : .black)
                            } else {
                                Button { activate(destination) } label: {
                                    Image(systemName: symbol)
                                }
                                .accessibilityLabel(label)
                                .foregroundStyle(isSample && !dimmed ? Color.black : Color.primary)
                            }
                        }
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
                .sheet(item: $route) { route in
                    switch route {
                    case .add:
                        placeholder(title: "Sample data", message: "Logging is unavailable in sample review mode.")
                    case .menu:
                        NavigationStack {
                            List {
                                #if DEBUG
                                NavigationLink("Storage check") { WatchStorageDiagnosticView() }
                                #endif
                                NavigationLink("Sample states") {
                                    samplePicker
                                        .navigationTitle("Samples")
                                }
                            }
                            .navigationTitle("Menu")
                        }
                    }
                }
        }
    }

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
                sensitivity: .high, isContinuous: false, isHapticFeedbackEnabled: true)
            .task {
                await Task.yield()
                guard !Task.isCancelled else { return }
                amountFocused = true
            }
    }

    @ViewBuilder
    private var pages: some View {
        if let syncedDisplayUnit {
            TabView(selection: $page) {
                todayContent.tag(Page.overview)
                if !isAdding {
                    WatchTodayDrinksView(drinks: drinks, displayUnit: syncedDisplayUnit)
                        .tag(Page.drinks)
                }
            }
            .tabViewStyle(.verticalPage)
        } else {
            todayContent
        }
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
                    if historyContainer != nil {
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
                    }
                    summaryContainer {
                        VStack(alignment: .trailing, spacing: 0) {
                            summaryWithControls(numberSize: numberSize)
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
                    circleButton("plus", label: isAdding ? "Cancel" : "Add drink", route: .add, size: diameter)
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
        .onAppear { isCrownFocused = isSample }
        .onChange(of: route) { _, route in
            isCrownFocused = isSample && route == nil && !dimmed
        }
        .onChange(of: dimmed) { _, dimmed in
            isCrownFocused = isSample && !dimmed && route == nil
        }
    }

    private var readoutAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.3)
    }

    @ViewBuilder
    private func summaryWithControls(numberSize: CGFloat) -> some View {
        let summary = VStack(alignment: .trailing, spacing: 0) {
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

        if isSample {
            summary
                .accessibilityHint("Turn the Digital Crown to adjust the sample hydration level.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: sampleProgress.wrappedValue += 0.05
                    case .decrement: sampleProgress.wrappedValue -= 0.05
                    @unknown default: break
                    }
                }
                .focusable(route == nil && !dimmed)
                .focused($isCrownFocused)
                .focusEffectDisabled()
                .digitalCrownRotation(crownInput, from: 0, through: 1.5 * crownTravelScale,
                    sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: false)
        } else {
            summary
        }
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

    /// Explicitly synthetic state/unit controls; selecting a state resets the Crown override.
    private var samplePicker: some View {
        List {
            Text("Sample data only. Turn the Crown on Today to explore 0–150%. Nothing is saved or synced.").font(.footnote)
            Picker("Sample iPhone unit", selection: $displayUnit) {
                ForEach(LiquidUnit.allCases) { unit in
                    Text(unit.rawValue).tag(unit)
                }
            }
            Text("Preview only. The finished Watch will use the iPhone’s selected unit.")
                .font(.footnote)
            ForEach(WatchTodaySample.allCases) { item in
                Button {
                    sample = item
                    crownProgress = max(0, item.snapshot.hydrationProgress ?? 0)
                    hasCrownOverride = false
                    self.route = nil
                } label: {
                    HStack {
                        Text(item.rawValue)
                        if sample == item && !hasCrownOverride { Image(systemName: "checkmark") }
                    }
                }
            }
        }
    }

    /// Shows an explanatory temporary route with a dismissal action.
    ///
    /// - Parameters:
    ///   - title: Heading identifying the future flow.
    ///   - message: Explanation of the unavailable functionality.
    /// - Returns: A scrollable placeholder that dismisses without saving data.
    private func placeholder(title: String, message: String) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(title).font(.headline)
                Text(message)
                Button("Done") { route = nil }
            }.padding()
        }
    }

    /// Keep Today mounted so the same liquid surface follows the draft in both directions.
    private func activate(_ destination: Route) {
        guard destination == .add, let syncedDisplayUnit else {
            route = destination
            return
        }
        page = .overview
        if !isAdding {
            draft = WatchQuickLog(unit: syncedDisplayUnit, enabledDrinkIDs: enabledDrinkIDs)
        }
        isAdding.toggle()
    }

    private func saveDrink() {
        guard isAdding, let historyContainer else { return }
        do {
            let store = WatchLocalStore(container: historyContainer)
            guard try draft.save(catalogue: { try Self.catalogueResult.get() },
                                 persist: { try store.save($0) }) else { return }
            isAdding = false
            onSave()
            WKInterfaceDevice.current().play(.success)
        } catch {
            failedToSave = true
            wateredLog("Watch drink could not be saved; draft retained.")
        }
    }

    private func circleButton(_ symbol: String, label: String, route: Route, size: CGFloat) -> some View {
        let rotated = route == .add && isAdding
        return circleButton(symbol, label: label, size: size, tint: rotated ? .red : nil,
                            rotated: rotated) { activate(route) }
    }

    /// Shared glass, submerged icon mask and opaque accessibility fallback.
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

    /// Full-screen water decoration; unknown hydration omits water and inactive display uses black.
    private var background: some View {
        WatchLiquidBackground(fraction: isAdding ? draft.fillFraction : presentation.liquidFraction, dimmed: dimmed,
                                     isActive: route == nil, variesWaves: isAdding, effect: liquidEffect)
    }

    /// Decorative leading-edge marks following system corner geometry and the shared text mask.
    private var ruler: some View {
        ZStack {
            rulerMarks(presentation.scaleTicks).opacity(isAdding ? 0 : 1)
            rulerMarks(draft.scaleTicks, showLabels: false).opacity(isAdding ? 1 : 0)
        }
        .animation(readoutAnimation, value: isAdding)
    }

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

/// The second Today page scrolls long histories with the same Digital Crown gesture.
private struct WatchTodayDrinksView: View {
    @ScaledMetric(relativeTo: .caption2) private var footerSize: CGFloat = 10
    let drinks: [DrinkEntry]
    let displayUnit: LiquidUnit

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text("Today’s Drinks")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if drinks.isEmpty {
                    Text("No drinks to show")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(drinks) { drink in
                        let category = Self.categoryIDs[drink.drinkID]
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

    /// Reads category identifiers from the bundled catalogue for display only.
    private static let categoryIDs: [String: String] = {
        struct CategoryReference: Decodable {
            let id: String
            let categoryID: String
        }

        let files = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "DrinkCatalogue") ?? []
        let decoder = JSONDecoder()
        var categories: [String: String] = [:]
        for file in files where file.lastPathComponent != "Manifest.json" {
            guard let data = try? Data(contentsOf: file),
                  let drinks = try? decoder.decode([CategoryReference].self, from: data) else { continue }
            for drink in drinks {
                categories[drink.id] = drink.categoryID
            }
        }
        return categories
    }()
}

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

#Preview { WatchTodayView() }
