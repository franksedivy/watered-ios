#if DEBUG
import Foundation
import SwiftData

/// Synthetic, persistent diagnostic store; never opens the WatchHistory database.
@MainActor
struct WatchStorageDiagnostic {
    enum Failure: Error { case injected, unexpectedState, verificationFailed }
    let url: URL

    /// Selects a dedicated sandbox subdirectory, separate from real Watch history.
    /// - Parameter root: Test-owned directory override; nil uses Application Support.
    /// - Throws: Directory lookup/creation errors. No existing data is deleted.
    init(root: URL? = nil) throws {
        let base = try root ?? FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = base.appendingPathComponent("WatchStorageDiagnostic-v1", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("synthetic.store")
    }

    /// Reopens storage and verifies every synthetic identity, timestamp and captured snapshot.
    /// - Returns: Verified row count, between zero and two.
    /// - Throws: Opening/fetch errors or verification failure; never reports corrupted data as success.
    func verify() throws -> Int {
        let store = try WatchLocalStore(url: url)
        let rows = try ModelContext(store.container).fetch(FetchDescriptor<PersistentDrinkEntry>())
        let expected = [Self.entry(retry: false), Self.entry(retry: true)]
        guard rows.count <= 2, Set(rows.map(\.id)).count == rows.count else { throw Failure.verificationFailed }
        for row in rows {
            guard let wanted = expected.first(where: { $0.id == row.id }),
                  let actual = row.drinkEntry(), row.deletedAt == nil,
                  actual.amount.value == wanted.amount.value, actual.amount.unit == wanted.amount.unit,
                  actual.date == wanted.date,
                  actual.createdAt == wanted.createdAt, actual.updatedAt == wanted.updatedAt,
                  actual.source == wanted.source, actual.catalogueSnapshot == wanted.catalogueSnapshot else {
                throw Failure.verificationFailed
            }
        }
        if rows.count == 1, rows.first?.id != expected[0].id { throw Failure.verificationFailed }
        wateredLog("Watch synthetic storage verification passed.")
        return rows.count
    }

    /// Saves the first synthetic row into an empty diagnostic store.
    /// - Throws: Unexpected state, persistence or read-back errors.
    func saveBaseline() throws {
        guard try verify() == 0 else { throw Failure.unexpectedState }
        try WatchLocalStore(url: url).save(Self.entry(retry: false))
        guard try verify() == 1 else { throw Failure.verificationFailed }
    }

    /// Injects a failure before committing the second row and verifies the baseline survives.
    /// - Throws: Unexpected state, an unexpected storage error, or failed rollback verification.
    /// - Important: This tests a controlled save failure, not physical process termination.
    func simulateFailure() throws {
        guard try verify() == 1 else { throw Failure.unexpectedState }
        do {
            try WatchLocalStore(url: url).save(Self.entry(retry: true)) { throw Failure.injected }
            throw Failure.verificationFailed
        } catch Failure.injected {
            guard try verify() == 1 else { throw Failure.verificationFailed }
            wateredLog("Watch synthetic failed-save rollback verified.")
        }
    }

    /// Retries the fixed second identity; repeated retries cannot duplicate it.
    /// - Throws: Unexpected state, save or verification errors.
    func retrySave() throws {
        guard try verify() == 1 else { throw Failure.unexpectedState }
        try WatchLocalStore(url: url).save(Self.entry(retry: true))
        guard try verify() == 2 else { throw Failure.verificationFailed }
    }

    /// Explicitly clears only synthetic rows, never deleting any database files.
    /// - Throws: Opening, fetch, save or verification errors.
    func reset() throws {
        let store = try WatchLocalStore(url: url)
        let context = ModelContext(store.container)
        context.autosaveEnabled = false
        for row in try context.fetch(FetchDescriptor<PersistentDrinkEntry>()) { context.delete(row) }
        try context.save()
        guard try verify() == 0 else { throw Failure.verificationFailed }
        wateredLog("Watch synthetic diagnostic reset requested and completed.")
    }

    /// Builds fixed facts so read-back verification survives an app relaunch.
    /// - Parameter retry: Whether to use the second test identity and negative hydration estimate.
    /// - Returns: A synthetic drink that never enters Today or Health export.
    private static func entry(retry: Bool) -> DrinkEntry {
        DrinkEntry(id: UUID(uuidString: retry ? "17500000-0000-0000-0000-000000000002" : "17500000-0000-0000-0000-000000000001")!,
            amount: .init(value: 250, unit: .milliliters), date: Date(timeIntervalSince1970: 1000),
            createdAt: Date(timeIntervalSince1970: 1001), updatedAt: Date(timeIntervalSince1970: 1002),
            catalogueSnapshot: .init(drinkID: "diagnostic", drinkName: "Synthetic storage check",
                caffeineVariant: .regular, shotCount: nil, hydrationContribution: retry ? -25 : nil,
                caffeineAmount: nil, catalogueVersion: "diagnostic-v1", calculationVersion: "diagnostic-v1",
                catalogueSchemaVersion: 6))
    }
}
#endif
