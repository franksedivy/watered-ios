import Foundation
import SwiftData
import Testing
@testable import Watered

/// Exercises actual separate disk stores at each durable save boundary, without Health I/O.
@MainActor
struct SeparatedDrinkSaveTests {
    private enum Failure: Error { case interrupted }

    // MARK: - Save Interruption

    /// A failure before local staging cannot leave either a drink or an export intent.
    @Test func stagingFailureLeavesNoDrinkOrWork() throws {
        try withStores { (history, health) throws in
            let drink = entry()
            #expect(throws: Failure.self) {
                try SeparatedDrinkSave.save(drink, history: history, health: health, client: client()) {
                    if case .stageHealth = $0 { throw Failure.interrupted }
                }
            }
            #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
            #expect(try rows(health).isEmpty)
        }
    }

    // GIVEN a staged export in a separate disk store
    // WHEN the history transaction rolls back
    // THEN no work remains before or after reopening
    @Test func historyRollbackDiscardsStagingImmediately() throws {
        try withDiskRecovery { (history, health) throws in
            #expect(throws: Failure.self) {
                try SeparatedDrinkSave.save(entry(), history: history, health: health, client: client()) {
                    if case .saveDrink = $0 { throw Failure.interrupted }
                }
            }
            #expect(try rows(health).isEmpty)
        } reopened: { (history, health) throws in
            try SeparatedDrinkSave.recover(history: history, health: health)
            try SeparatedDrinkSave.recover(history: history, health: health)
            #expect(try rows(health).isEmpty)
            #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        }
    }

    /// Once history commits, failed activation reports success and recovery reuses frozen eligibility.
    @Test func interruptionAfterDrinkCommitRecoversFrozenWorkExactlyOnce() throws {
        let drink = entry()
        var frozen: Data?
        try withDiskRecovery { (history, health) throws in
            let result = try SeparatedDrinkSave.save(drink, history: history, health: health, client: client()) {
                if case .activateHealth = $0 { throw Failure.interrupted }
            }
            #expect(result == .savedWithPendingHealthActivation)
            frozen = try #require(rows(health).first).payload
            #expect(try rows(health).first?.status == "awaitingDrink")
        } reopened: { (history, health) throws in
            // Changed consent cannot erase or create creation-time eligibility during recovery.
            try HealthExportPersistence.setEnabled(false, in: ModelContext(health))
            #expect(throws: Failure.self) {
                try SeparatedDrinkSave.recover(history: history, health: health, beforeSave: { throw Failure.interrupted })
            }
            #expect(try rows(health).first?.status == "awaitingDrink")
            try SeparatedDrinkSave.recover(history: history, health: health)
            try SeparatedDrinkSave.recover(history: history, health: health)
            let work = try rows(health)
            #expect(work.count == 1)
            #expect(work.first?.payload == frozen)
            #expect(work.first?.status == "pending")
            #expect(work.first?.entryID == drink.id)
            let records = try ModelContext(history).fetch(FetchDescriptor<PersistentDrinkEntry>())
            #expect(records.count == 1)
            let saved = try #require(records.first?.drinkEntry())
            #expect(saved.id == drink.id)
            #expect(saved.catalogueSnapshot == drink.catalogueSnapshot)
            #expect(saved.loggedAt == drink.loggedAt)
            #expect(throws: DrinkEntryPersistence.SaveError.self) {
                try SeparatedDrinkSave.save(drink, history: history, health: health, client: client())
            }
            #expect(try rows(health).count == 1)
        }
    }

    // MARK: - Health Eligibility and Existing Work

    /// Disabled consent never becomes an export merely because it is enabled after a saved drink.
    @Test func disabledConsentDoesNotBackfill() throws {
        try withStores { (history, health) throws in
            try HealthExportPersistence.setEnabled(false, in: ModelContext(health))
            #expect(try SeparatedDrinkSave.save(entry(), history: history, health: health,
                client: client()) == .saved)
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            try SeparatedDrinkSave.recover(history: history, health: health)
            #expect(try rows(health).isEmpty)
        }
    }

    /// Successful activation keeps invalid work invalid and never resets completed jobs on recovery.
    @Test func invalidAndAcknowledgedWorkRetainsState() throws {
        try withStores { (history, health) throws in
            let invalid = entry(water: -1)
            #expect(try SeparatedDrinkSave.save(invalid, history: history, health: health,
                client: client()) == .saved)
            #expect(try rows(health).first?.status == "invalid")
            let valid = entry()
            _ = try SeparatedDrinkSave.save(valid, history: history, health: health, client: client())
            let context = ModelContext(health)
            let row = try #require(context.fetch(FetchDescriptor<PersistentHealthExport>()).first { $0.entryID == valid.id })
            row.status = "succeeded"
            row.mayHaveWritten = true
            row.attemptCount = 3
            try context.save()
            try SeparatedDrinkSave.recover(history: history, health: health)
            let saved = try #require(rows(health).first { $0.entryID == valid.id })
            #expect(saved.status == "succeeded")
            #expect(saved.mayHaveWritten && saved.attemptCount == 3)
        }
    }

    /// Reusing an identity cannot overwrite existing local acknowledgements or retry state.
    @Test func existingHealthWorkRejectsNewSave() throws {
        try withStores { (history, health) throws in
            let drink = entry()
            let context = ModelContext(health)
            let existing = PersistentHealthExport(entryID: drink.id, type: .water, payload: nil)
            existing.status = "succeeded"
            existing.mayHaveWritten = true
            context.insert(existing)
            try context.save()
            #expect(throws: SeparatedDrinkSave.SaveError.self) {
                try SeparatedDrinkSave.save(drink, history: history, health: health, client: client())
            }
            #expect(try rows(health).first?.status == "succeeded")
            #expect(try ModelContext(history).fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0)
        }
    }

    // MARK: - Fixtures and Store Helpers

    /// Creates a deterministic captured drink; only its UUID is new for each call.
    /// - Parameter water: Captured water estimate, including invalid fixture values.
    /// - Returns: A synthetic entry with no catalogue lookup.
    private func entry(water: Double = 170) -> DrinkEntry {
        DrinkEntry(amount: .init(value: 200, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000), createdAt: Date(timeIntervalSince1970: 2000),
            catalogueSnapshot: .init(drinkID: "synthetic", drinkName: "Synthetic", caffeineVariant: .regular,
                shotCount: nil, hydrationContribution: 170, caffeineAmount: 40,
                catalogueVersion: "original", calculationVersion: "original", catalogueSchemaVersion: 6,
                waterAmount: water))
    }

    /// Returns a permission-only fake: water is eligible and caffeine remains denied.
    private func client() -> FakeHealthKitClient {
        FakeHealthKitClient(statuses: [.water: .authorized, .caffeine: .denied])
    }

    /// Reads committed local work through a fresh context; propagates fetch errors.
    ///
    /// - Parameter container: Device-local store holding staged or activated Health work.
    private func rows(_ container: ModelContainer) throws -> [PersistentHealthExport] {
        try ModelContext(container).fetch(FetchDescriptor<PersistentHealthExport>())
    }

    /// Runs an operation against separate stores and cleans up only the synthetic fixture directory.
    /// - Parameter operation: The save scenario to exercise.
    /// - Throws: Fixture setup or scenario errors.
    private func withStores(_ operation: (ModelContainer, ModelContainer) throws -> Void) throws {
        try withDiskRecovery(operation, reopened: { _, _ in })
    }

    /// Releases both containers before reopening the same files to exercise durable recovery.
    /// - Parameters:
    ///   - operation: Work performed before the simulated process boundary.
    ///   - reopened: Recovery assertions against newly opened containers.
    /// - Throws: Fixture setup, save, recovery or assertion errors.
    private func withDiskRecovery(_ operation: (ModelContainer, ModelContainer) throws -> Void,
                                  reopened: (ModelContainer, ModelContainer) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try openStores(folder: folder) { (history, health) throws in
            try HealthExportPersistence.setEnabled(true, in: ModelContext(health))
            try operation(history, health)
        }
        try openStores(folder: folder, operation: reopened)
    }

    /// Opens a history-only store and a Health-only store, both explicitly cloud-disabled.
    /// - Parameters:
    ///   - folder: The isolated fixture directory.
    ///   - operation: Work scoped to the lifetime of these containers.
    /// - Throws: Container initialization or operation errors.
    private func openStores(folder: URL, operation: (ModelContainer, ModelContainer) throws -> Void) throws {
        let history = try ModelContainer(for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(url: folder.appendingPathComponent("history.store"), cloudKitDatabase: .none))
        let healthSchema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let health = try ModelContainer(for: healthSchema,
            configurations: ModelConfiguration(schema: healthSchema,
                url: folder.appendingPathComponent("health.store"), cloudKitDatabase: .none))
        try operation(history, health)
    }
}
