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

    /// Copies the earliest known deletion time to unmarked rows without rewriting existing markers.
    ///
    /// - Parameter copies: Rows sharing one logical drink UUID in the caller’s context.
    private static func propagateMarker(in copies: [PersistentDrinkEntry]) {
        guard let marker = copies.compactMap(\.deletedAt).min() else { return }
        for copy in copies where copy.deletedAt == nil { copy.deletedAt = marker }
    }

}
