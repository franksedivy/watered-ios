#if targetEnvironment(simulator)
import Foundation
import SwiftData

/// Populates a fresh simulator store once per launch. Repeated calls would insert more records.
enum WatchSimulatorHistory {
    /// Seeds local-day examples into the simulator’s in-memory history.
    ///
    /// - Parameter container: An empty, in-memory simulator store with the shared history schema.
    /// - Throws: A save error if the synthetic settings and drinks cannot be committed together.
    @MainActor
    static func seed(in container: ModelContainer) throws {
        let context = ModelContext(container)
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let elapsed = now.timeIntervalSince(start)
        let examples: [(id: String, name: String, millilitres: Double)] = [
            ("still-water", "Still water", 250),
            ("herbal-tea", "Herbal tea", 200),
            ("lemonade", "Sparkling lemonade", 330),
            ("fruit-juice", "Fruit juice", 180)
        ]

        context.insert(PersistentAppSettings(displayUnitID: LiquidUnit.milliliters.persistenceIdentifier,
            dailyGoalValue: 2100, dailyGoalUnitID: LiquidUnit.milliliters.persistenceIdentifier))
        for (index, example) in examples.enumerated() {
            let time = start.addingTimeInterval(elapsed * Double(index + 1) / Double(examples.count + 1))
            let drink = DrinkEntry(amount: .init(value: example.millilitres, unit: .milliliters),
                date: time, createdAt: time, updatedAt: time,
                catalogueSnapshot: .init(drinkID: example.id, drinkName: example.name,
                    caffeineVariant: .regular, shotCount: nil, hydrationContribution: example.millilitres,
                    caffeineAmount: 0, catalogueVersion: "sample", calculationVersion: "sample",
                    catalogueSchemaVersion: nil))
            context.insert(PersistentDrinkEntry(drinkEntry: drink))
        }
        try context.save()
    }
}
#endif
