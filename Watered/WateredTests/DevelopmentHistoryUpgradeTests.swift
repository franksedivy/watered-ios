#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Watered

@MainActor
struct DevelopmentHistoryUpgradeTests {
    @Test func developmentUpgradeCopiesOnceAndReusesLocalHealth() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try AppStores.open(legacyURL: directory.appendingPathComponent("unused-legacy.store"),
            directory: directory.appendingPathComponent("original"))
        let history = ModelContext(source.history)
        let now = Date()
        for value in [541.0, 573, 589] {
            let drink = DrinkEntry(amount: .init(value: value, unit: .milliliters), date: now,
                catalogueSnapshot: .init(drinkID: "still-water", drinkName: "Water",
                    caffeineVariant: .regular, shotCount: nil, hydrationContribution: value,
                    caffeineAmount: 0, catalogueVersion: "test", calculationVersion: "test",
                    catalogueSchemaVersion: 6, waterAmount: value))
            let row = PersistentDrinkEntry(drinkEntry: drink)
            if value == 589 { row.deletedAt = now }
            history.insert(row)
        }
        history.insert(PersistentAppSettings(displayUnitID: "milliliters", dailyGoalValue: 3150,
                                             dailyGoalUnitID: "milliliters"))
        for value in [2700.0, 3150] {
            let goal = HydrationGoal(amount: .init(value: value, unit: .milliliters))
            history.insert(PersistentHydrationGoalChange(change: .init(goal: goal, changedAt: now, source: .manual)))
        }
        try history.save()
        let health = ModelContext(source.health)
        let drink = try #require(history.fetch(FetchDescriptor<PersistentDrinkEntry>()).first { $0.volumeValue == 573 })
        let job = PersistentHealthExport(entryID: drink.id, type: .water, payload: nil)
        job.attemptCount = 3
        health.insert(job)
        try health.save()
        let destination = directory.appendingPathComponent(AppStores.developmentHistoryDirectoryName)
        let migrated = try AppStores.openDevelopmentHistory(from: source, in: destination, cloud: .none)
        #expect(migrated.health === source.health)
        let sourceRows = try ModelContext(source.history).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let context = ModelContext(migrated.history)
        let migratedRows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        #expect(sourceRows.count == 3 && Set(sourceRows.map(\.id)) == Set(migratedRows.map(\.id)))
        #expect(migratedRows.first { $0.volumeValue == 589 }?.deletedAt != nil)
        #expect(try context.fetch(FetchDescriptor<PersistentAppSettings>()).first?.dailyGoalValue == 3150)
        #expect(try context.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 2)

        let visible = try #require(migratedRows.first { $0.deletedAt == nil })
        context.delete(visible)
        try context.save()
        let reopened = try AppStores.openDevelopmentHistory(from: source, in: destination, cloud: .none)
        #expect(try ModelContext(reopened.history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 2)
        #expect(try ModelContext(source.history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 3)
        #expect(try ModelContext(reopened.health).fetch(FetchDescriptor<PersistentHealthExport>()).first?.attemptCount == 3)
    }

}
#endif
