import Foundation
import Observation

/// A still-water draft. Failure retains the amount and resolved entry for an explicit retry.
@MainActor
@Observable
final class WatchQuickLog {
    let unit: LiquidUnit
    let amounts: [Double]
    var selectedAmount: Double {
        didSet {
            if selectedAmount != oldValue { pendingEntry = nil }
        }
    }
    private(set) var savedEntry: DrinkEntry?
    private var pendingEntry: DrinkEntry?

    init(unit: LiquidUnit) {
        self.unit = unit
        amounts = unit == .milliliters ? [150, 250, 500] : [4, 8, 16]
        selectedAmount = unit == .milliliters ? 250 : 8
    }

    /// Resolves shared catalogue facts once per selection and publishes success only after commit.
    /// A completed draft cannot create another entry, including while its sheet dismisses.
    @discardableResult
    func save(catalogue: () throws -> DrinkCatalogue,
              persist: (DrinkEntry) throws -> Void,
              now: () -> Date = Date.init) throws -> Bool {
        guard savedEntry == nil else { return false }
        if pendingEntry == nil {
            let amount = DrinkAmount(value: selectedAmount, unit: unit)
            let resolver = try DrinkCatalogueSnapshotResolver(catalogue: catalogue())
            let snapshot = try resolver.resolve(drinkID: "still-water", amount: amount)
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
