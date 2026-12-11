import Foundation
import SwiftData

/// Copies committed history into an unpublished, cloud-disabled store before it is opened for sync.
@MainActor
enum HistoryMigration {
    enum Failure: Error { case destinationNotEmpty }

    /// Copies saved facts and deletion markers without invoking creation or Health export.
    /// - Parameters:
    ///   - source: Existing local history. The caller must suspend its writers during the copy.
    ///   - destination: An empty, unpublished history container with CloudKit disabled.
    ///   - beforeSave: Optional failure injection before the single commit.
    /// - Throws: Fetch, validation or save errors. The destination transaction rolls back.
    static func copy(from source: ModelContainer, to destination: ModelContainer,
                     beforeSave: () throws -> Void = {}) throws {
        let original = ModelContext(source)
        let staged = ModelContext(destination)
        staged.autosaveEnabled = false
        guard try staged.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 0,
              try staged.fetchCount(FetchDescriptor<PersistentAppSettings>()) == 0,
              try staged.fetchCount(FetchDescriptor<PersistentHydrationGoalChange>()) == 0 else {
            throw Failure.destinationNotEmpty
        }
        do {
            for row in try original.fetch(FetchDescriptor<PersistentDrinkEntry>()) {
                staged.insert(PersistentDrinkEntry(copying: row))
            }
            for row in try original.fetch(FetchDescriptor<PersistentAppSettings>()) {
                staged.insert(PersistentAppSettings(copying: row))
            }
            for row in try original.fetch(FetchDescriptor<PersistentHydrationGoalChange>()) {
                staged.insert(PersistentHydrationGoalChange(copying: row))
            }
            try beforeSave()
            try staged.save()
        } catch {
            staged.rollback()
            throw error
        }
    }

    enum MergeFailure: Error { case duplicateDrinkID, duplicateGoalID }
    enum Checkpoint { case beforeCommit, afterCommit }

    /// Imports local history into a reconciled replica before starting app writers.
    /// - Parameters:
    ///   - source: Original local store, retained without writes.
    ///   - replica: Existing replica whose committed rows are available for reconciliation.
    ///   - checkpoint: Interruption hook before commit or after commit but before startup resumes.
    /// - Throws: Duplicate input identities, persistence errors or an injected interruption.
    /// - Important: The caller must establish account and import readiness. This operation
    ///   reconciles only rows already present in the replica. It cannot classify a UUID that
    ///   has yet to arrive from CloudKit.
    static func mergeExistingInstall(from source: ModelContainer, into replica: ModelContainer,
                                     checkpoint: (Checkpoint) throws -> Void = { _ in }) throws {
        let local = ModelContext(source)
        let destination = ModelContext(replica)
        destination.autosaveEnabled = false

        let localDrinks = try local.fetch(FetchDescriptor<PersistentDrinkEntry>())
        let replicaDrinks = try destination.fetch(FetchDescriptor<PersistentDrinkEntry>())
        let localGoals = try local.fetch(FetchDescriptor<PersistentHydrationGoalChange>())
        let replicaGoals = try destination.fetch(FetchDescriptor<PersistentHydrationGoalChange>())
        guard Set(localDrinks.map(\.id)).count == localDrinks.count else {
            throw MergeFailure.duplicateDrinkID
        }
        guard Set(localGoals.map(\.id)).count == localGoals.count,
              Set(replicaGoals.map(\.id)).count == replicaGoals.count else {
            throw MergeFailure.duplicateGoalID
        }

        let drinksByID = Dictionary(grouping: replicaDrinks, by: \.id)
        let goalIDs = Set(replicaGoals.map(\.id))
        let settings = try local.fetch(FetchDescriptor<PersistentAppSettings>())
        let replicaSettings = try destination.fetch(FetchDescriptor<PersistentAppSettings>())
        let settingIDs = Set(replicaSettings.map(\.id))
        do {
            for row in localDrinks {
                if let existing = drinksByID[row.id] {
                    propagateMarker(in: existing, fallback: row.deletedAt)
                } else {
                    destination.insert(PersistentDrinkEntry(copying: row))
                }
            }
            for row in localGoals where !goalIDs.contains(row.id) {
                destination.insert(PersistentHydrationGoalChange(copying: row))
            }
            // Existing replica preferences win. Use the same resolver as app startup
            // when the local store has multiple candidates for a missing settings ID.
            for (id, rows) in Dictionary(grouping: settings, by: \.id) {
                if !settingIDs.contains(id), let preferred = AppSettingsResolver.preferred(in: rows) {
                    destination.insert(PersistentAppSettings(copying: preferred))
                }
            }
            try checkpoint(.beforeCommit)
            if destination.hasChanges { try destination.save() }
        } catch {
            destination.rollback()
            throw error
        }
        // A retry after this point sees committed UUIDs and never inserts them again.
        try checkpoint(.afterCommit)
    }

    /// Applies persisted deletion evidence to unmarked copies of the same drink UUID.
    /// Existing timestamps and captured facts are preserved. Physical cloud records are retained.
    /// - Parameter replica: The shared history store after a possible import.
    /// - Throws: Fetch or save errors. An unsuccessful save rolls back.
    static func reconcileArrivals(in replica: ModelContainer) throws {
        let context = ModelContext(replica)
        context.autosaveEnabled = false
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        for copies in Dictionary(grouping: rows, by: \.id).values where copies.count > 1 {
            propagateMarker(in: copies)
        }
        guard context.hasChanges else { return }
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }

    private static func propagateMarker(in copies: [PersistentDrinkEntry], fallback: Date? = nil) {
        guard let marker = copies.compactMap(\.deletedAt).min() ?? fallback else { return }
        for copy in copies where copy.deletedAt == nil { copy.deletedAt = marker }
    }

}
