import Foundation
import Observation

/// A drink draft. Failure retains the drink, amount and captured entry for an explicit retry.
@MainActor
@Observable
final class WatchQuickLog {
    let unit: LiquidUnit
    private let catalogue: DrinkCatalogue?
    private var selection: AddDrinkVolumeSelection
    private(set) var amounts: [Double]
    let enabledDrinkIDs: Set<String>
    var selectedDrinkID = "still-water" {
        didSet {
            guard selectedDrinkID != oldValue else { return }
            pendingEntry = nil
            let serving = self.serving
            selection.applyServingDefault(serving?.value)
            amounts = selection.options(in: unit)
            if let stop = serving?.displayValue(in: unit), !amounts.contains(stop) {
                amounts.append(stop)
                amounts.sort()
            }
        }
    }

    /// Excludes unknown or retired identifiers without changing stored preferences.
    ///
    /// - Parameter catalogue: Current definitions used for display order and availability.
    /// - Returns: Enabled, active drinks in catalogue order.
    func availableDrinks(in catalogue: DrinkCatalogue) -> [DrinkDefinition] {
        catalogue.orderedCategories.flatMap { catalogue.activeDrinks(inCategoryID: $0.id) }
            .filter { enabledDrinkIDs.contains($0.id) }
    }

    private var serving: AddDrinkVolumeSelection? {
        guard let ml = catalogue?.drink(withID: selectedDrinkID)?.defaultVolume,
              ml.isFinite, ml > 0 else { return nil }
        return AddDrinkVolumeSelection(value: ml, unit: .milliliters)
    }

    var selectedAmount: Double {
        get { selection.displayValue(in: unit) }
        set {
            guard newValue != selectedAmount else { return }
            pendingEntry = nil
            // Returning to a serving by Crown is a manual choice, still exact in ml.
            if let serving, serving.displayValue(in: unit) == newValue {
                selection.select(serving.value, displayedAs: .milliliters)
            } else {
                selection.select(newValue, displayedAs: unit)
            }
        }
    }

    private(set) var savedEntry: DrinkEntry?
    /// Retry the same UUID, timestamp and facts until a drink or amount change invalidates them.
    private var pendingEntry: DrinkEntry?
    #if DEBUG
    @ObservationIgnored private var hasAttemptedSave = false
    #endif

    /// Starts a draft using the preferences available when Add opens.
    ///
    /// - Parameters:
    ///   - unit: Unit for the initial amount and Crown presets.
    ///   - enabledDrinkIDs: Allowed catalogue identifiers. Still water is always included.
    ///   - catalogue: Bundled definitions providing drink-specific Crown stops when available.
    init(unit: LiquidUnit, enabledDrinkIDs: Set<String> = ["still-water"], catalogue: DrinkCatalogue? = nil) {
        self.catalogue = catalogue
        self.enabledDrinkIDs = enabledDrinkIDs.union(["still-water"])
        self.unit = unit
        amounts = AddDrinkVolumeSelection.presets(for: unit)
        selection = AddDrinkVolumeSelection(value: unit == .milliliters ? 250 : 8, unit: unit)
    }

    /// Equal Crown steps select unevenly spaced serving sizes.
    var amountIndex: Int {
        get { amounts.firstIndex(of: selectedAmount) ?? 0 }
        set { selectedAmount = amounts[min(max(newValue, 0), amounts.count - 1)] }
    }

    /// The largest Crown preset fills the Add ruler independently of the daily goal.
    private var capacity: Double { amounts.last ?? 0 }

    var fillFraction: Double {
        guard capacity > 0 else { return 0 }
        return min(selectedAmount / capacity, 1)
    }

    /// Five intervals per quarter keep the marks aligned with a two-litre Today ruler.
    var scaleTicks: [WatchTodayPresentation.Tick] {
        let suffix = unit == .milliliters ? "ml" : "oz"
        return (1..<20).map { index in
            let fraction = Double(index) / 20
            let label = index.isMultiple(of: 5) ? "\(Int(capacity * fraction))\(suffix)" : nil
            return WatchTodayPresentation.Tick(id: index, fraction: fraction, label: label)
        }
    }

    enum SaveEvent: String {
        case submitted
        case retry = "retry submitted"
        case preparationFailed = "preparation failed, draft retained"
        case persistenceFailed = "local save failed, draft retained"
        case committed = "saved locally"
    }

    /// Resolves shared catalogue facts once per selection and publishes success only after commit.
    /// A completed draft cannot create another entry, including during the return to Today.
    ///
    /// - Parameters:
    ///   - catalogue: Loads definitions only when the selection needs a new snapshot.
    ///   - persist: Must return only after local commit. Throw on failure to keep the draft available for retry.
    ///   - log: Receives fixed diagnostics for this attempt.
    ///   - now: Supplies the creation and logging time, reused on retry until the selection changes.
    /// - Returns: True for a new commit, false if the draft already completed.
    /// - Throws: An unavailable selection, catalogue resolution error or persistence failure.
    @discardableResult
    func save(catalogue: () throws -> DrinkCatalogue,
              persist: (DrinkEntry) throws -> Void,
              log: (SaveEvent) -> Void = { wateredLog("Watch | Add Drink | \($0.rawValue)") },
              now: () -> Date = Date.init) throws -> Bool {
        guard savedEntry == nil else { return false }
        #if DEBUG
        log(hasAttemptedSave ? .retry : .submitted)
        hasAttemptedSave = true
        #endif
        do {
            try prepare(catalogue: catalogue, now: now)
        } catch {
            log(.preparationFailed)
            throw error
        }
        guard let entry = pendingEntry else { return false }
        do {
            try persist(entry)
        } catch {
            log(.persistenceFailed)
            throw error
        }
        savedEntry = entry
        log(.committed)
        return true
    }

    private func prepare(catalogue: () throws -> DrinkCatalogue, now: () -> Date) throws {
        guard enabledDrinkIDs.contains(selectedDrinkID) else {
            throw DrinkCatalogueSnapshotResolver.ResolutionError.unavailableDrink(selectedDrinkID)
        }
        if pendingEntry == nil {
            let amount = selection.amount
            let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue())
            let snapshot = try resolver.resolve(drinkID: selectedDrinkID, amount: amount)
            let date = now()
            pendingEntry = DrinkEntry(amount: amount, date: date, createdAt: date,
                                     updatedAt: date, source: .appleWatch, catalogueSnapshot: snapshot)
        }
    }
}
