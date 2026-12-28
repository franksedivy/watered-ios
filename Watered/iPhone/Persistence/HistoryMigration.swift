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
}
