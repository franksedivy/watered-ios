import Foundation
import Observation

/// A drink draft. Failure retains the drink, amount and captured entry for an explicit retry.
@MainActor
@Observable
final class WatchQuickLog {
    let unit: LiquidUnit
    let amounts: [Double]
    let enabledDrinkIDs: Set<String>
    var selectedDrinkID = "still-water" {
        didSet {
            if selectedDrinkID != oldValue { pendingEntry = nil }
        }
    }

    /// Uses catalogue ordering and excludes unknown or retired definitions from new logs.
    func availableDrinks(in catalogue: DrinkCatalogue) -> [DrinkDefinition] {
        catalogue.orderedCategories.flatMap { catalogue.activeDrinks(inCategoryID: $0.id) }
            .filter { enabledDrinkIDs.contains($0.id) }
    }

    var selectedAmount: Double {
        didSet {
            if selectedAmount != oldValue { pendingEntry = nil }
        }
    }
    private(set) var savedEntry: DrinkEntry?
    /// Retry the same UUID, timestamp and facts until a drink or amount change invalidates them.
    private var pendingEntry: DrinkEntry?

    init(unit: LiquidUnit, enabledDrinkIDs: Set<String> = ["still-water"]) {
        self.enabledDrinkIDs = enabledDrinkIDs.union(["still-water"])
        self.unit = unit
        amounts = AddDrinkVolumeSelection.presets(for: unit)
        selectedAmount = unit == .milliliters ? 250 : 8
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

    /// Resolves shared catalogue facts once per selection and publishes success only after commit.
    /// A completed draft cannot create another entry, including during the return to Today.
    @discardableResult
    func save(catalogue: () throws -> DrinkCatalogue,
              persist: (DrinkEntry) throws -> Void,
              now: () -> Date = Date.init) throws -> Bool {
        guard savedEntry == nil else { return false }
        guard enabledDrinkIDs.contains(selectedDrinkID) else {
            throw DrinkCatalogueSnapshotResolver.ResolutionError.unavailableDrink(selectedDrinkID)
        }
        if pendingEntry == nil {
            let amount = DrinkAmount(value: selectedAmount, unit: unit)
            let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue())
            let snapshot = try resolver.resolve(drinkID: selectedDrinkID, amount: amount)
            let date = now()
            pendingEntry = DrinkEntry(amount: amount, date: date, createdAt: date,
                                     updatedAt: date, catalogueSnapshot: snapshot)
        }
        guard let entry = pendingEntry else { return false }
        try persist(entry)
        savedEntry = entry
        return true
    }
}
