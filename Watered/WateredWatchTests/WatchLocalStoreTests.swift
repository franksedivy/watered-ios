import Foundation
import SwiftData
import Testing
@testable import Watered

/// Runs the Watch storage implementation in the hosted iOS unit suite; device checks remain separate.
@MainActor
struct WatchLocalStoreTests {
    private enum Failure: Error { case interrupted }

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

    /// Saves and releases all contexts before opening a new container; throws on persistence failure.
    private func saveAndRelease(_ entry: DrinkEntry, at url: URL) throws {
        try WatchLocalStore(url: url).save(entry)
    }

    /// Injects a failure before commit; throws if setup fails.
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
