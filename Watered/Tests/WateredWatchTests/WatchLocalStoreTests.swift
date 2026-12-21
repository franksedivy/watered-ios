import Foundation
import SwiftData
import Testing
@testable import Watered

/// Runs the Watch storage implementation in the hosted iOS unit suite; device checks remain separate.
@MainActor
struct WatchLocalStoreTests {
    private enum Failure: Error { case interrupted }

    // MARK: - Local Storage

    /// Both targets compile this exact shared schema, without Health or cloud configuration.
    @Test func schemaAndConfigurationAreLocal() throws {
        let store = try WatchLocalStore(inMemory: true)
        #expect(SharedHistorySchema.hasCompatibleDefaults())
        #expect(Set(store.container.schema.entities.map(\.name)) ==
            ["PersistentDrinkEntry", "PersistentAppSettings", "PersistentHydrationGoalChange"])
        for configuration in store.container.configurations {
            #expect(configuration.cloudKitContainerIdentifier == nil)
            #expect(configuration.groupAppContainerIdentifier == nil)
            #expect(configuration.isStoredInMemoryOnly)
        }
    }

    /// Disk reopening preserves captured facts, unknown estimates and stable identity.
    @Test func savedDrinkSurvivesReopening() throws {
        try withStoreURL { url in
            let drink = entry()
            try saveAndRelease(drink, at: url)
            let reopened = try WatchLocalStore(url: url)
            let rows = try ModelContext(reopened.container).fetch(FetchDescriptor<PersistentDrinkEntry>())
            let row = try #require(rows.first)
            #expect(rows.count == 1)
            #expect(row.id == drink.id)
            #expect(row.loggedAt == drink.date && row.createdAt == drink.createdAt)
            #expect(row.updatedAt == drink.updatedAt)
            #expect(row.hydrationContribution == -25)
            #expect(row.caffeineAmount == nil)
            #expect(row.catalogueDrinkName == drink.catalogueSnapshot.drinkName)
            #expect(row.catalogueVersion == "captured")
            #expect(row.volumeValue == drink.amount.value)
        }
    }

    /// A failed insert leaves earlier history intact, then retry saves once and rejects duplicates.
    @Test func failedSaveCanRetryWithoutDuplicates() throws {
        try withStoreURL { url in
            let first = entry()
            let second = entry()
            try saveAndRelease(first, at: url)
            try failAndRelease(second, at: url)
            let reopened = try WatchLocalStore(url: url)
            #expect(try ModelContext(reopened.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 1)
            try reopened.save(second)
            #expect(throws: WatchLocalStore.StoreError.self) { try reopened.save(second) }
            #expect(try ModelContext(reopened.container).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 2)
        }
    }

    /// An invalid store location must fail rather than choose an empty fallback store.
    @Test func openingFailureDoesNotReset() throws {
        try withStoreURL { url in
            try Data("synthetic sentinel".utf8).write(to: url.deletingLastPathComponent().appendingPathComponent("blocked"))
            let blocked = url.deletingLastPathComponent().appendingPathComponent("blocked")
            #expect(throws: (any Error).self) { try WatchLocalStore(url: blocked.appendingPathComponent("history.store")) }
            #expect(try String(contentsOf: blocked, encoding: .utf8) == "synthetic sentinel")
        }
    }

    // MARK: - Synced History

    @Test func todayUsesSyncedPreferencesAndCountsVisibleUUIDOnce() throws {
        let store = try WatchLocalStore(inMemory: true)
        let context = ModelContext(store.container)
        let drink = entry()
        context.insert(PersistentDrinkEntry(drinkEntry: drink))
        context.insert(PersistentDrinkEntry(drinkEntry: drink))
        try context.save()
        #expect(try WatchTodayHistory.load(from: store.container) == nil)

        context.insert(PersistentAppSettings(displayUnitID: "usFluidOunces", dailyGoalValue: 3100,
                                             dailyGoalUnitID: "milliliters"))
        try context.save()
        let imported = try #require(try WatchTodayHistory.load(from: store.container))
        let today = imported.snapshot(at: drink.loggedAt)
        #expect(imported.settings.displayUnit == .usFluidOunces)
        #expect(today.goalVolume.value == 3100)
        #expect(today.drinkCount == 1)
        #expect(today.totalHydrationVolume?.value == -25)
        let listedDrink = try #require(imported.drinks(on: drink.loggedAt).first)
        #expect(listedDrink.id == drink.id)
        #expect(listedDrink.displayName == "Captured")
        #expect(listedDrink.amount.value == 250)
        #expect(listedDrink.loggedAt == drink.loggedAt)
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: drink.loggedAt))
        #expect(imported.snapshot(at: tomorrow).drinkCount == 0)

        let marker = PersistentDrinkEntry(drinkEntry: drink)
        marker.deletedAt = drink.updatedAt
        context.insert(marker)
        try context.save()
        let afterDeletion = try #require(try WatchTodayHistory.load(from: store.container))
        #expect(afterDeletion.drinks(on: drink.loggedAt).isEmpty)
        #expect(afterDeletion.snapshot(at: drink.loggedAt).drinkCount == 0)
        #expect(try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 3)
    }

    // MARK: - Store Helpers

    /// Saves and releases all contexts before opening a new container; throws on persistence failure.
    ///
    /// - Parameters:
    ///   - entry: Captured drink to verify after reopening.
    ///   - url: Temporary store shared by the save and reopen phases.
    private func saveAndRelease(_ entry: DrinkEntry, at url: URL) throws {
        try WatchLocalStore(url: url).save(entry)
    }

    /// Injects a failure before commit; throws if setup fails.
    ///
    /// - Parameters:
    ///   - entry: Drink whose insertion must roll back.
    ///   - url: Temporary store reopened to check that no insertion survived.
    private func failAndRelease(_ entry: DrinkEntry, at url: URL) throws {
        let store = try WatchLocalStore(url: url)
        #expect(throws: Failure.self) { try store.save(entry) { throw Failure.interrupted } }
    }

    /// Supplies an isolated disk URL; removes only synthetic files afterward.
    /// - Parameter operation: Test assertions using the store URL.
    /// - Throws: Filesystem or assertion setup errors.
    private func withStoreURL(_ operation: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try operation(directory.appendingPathComponent("history.store"))
    }

    /// Returns synthetic immutable facts without catalogue or Health access.
    private func entry() -> DrinkEntry {
        DrinkEntry(amount: .init(value: 250, unit: .milliliters), date: Date(timeIntervalSince1970: 1000),
            createdAt: Date(timeIntervalSince1970: 1001), updatedAt: Date(timeIntervalSince1970: 1002),
            catalogueSnapshot: .init(drinkID: "fixture", drinkName: "Captured", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: -25, caffeineAmount: nil,
                catalogueVersion: "captured", calculationVersion: "captured", catalogueSchemaVersion: 6))
    }
}
