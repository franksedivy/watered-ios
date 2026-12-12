import Foundation
import SwiftData

/// Watch history writes commit locally without Health work or waiting for cloud delivery.
@MainActor
final class WatchLocalStore {
    let container: ModelContainer
    enum StoreError: Error { case incompatibleSchema, duplicateEntry }

    /// Uses the app's existing history replica, including its configured cloud transport.
    init(container: ModelContainer) {
        self.container = container
    }

    /// Opens a local store without resetting existing data on failure.
    /// - Parameters:
    ///   - url: Explicit synthetic store URL for tests; nil selects the Watch sandbox store.
    ///   - inMemory: Isolates previews/tests from persistent files.
    /// - Throws: Schema compatibility or SwiftData opening errors.
    init(url: URL? = nil, inMemory: Bool = false) throws {
        guard SharedHistorySchema.hasCompatibleDefaults() else {
            wateredLog("Watch local schema validation failed.")
            throw StoreError.incompatibleSchema
        }
        let schema = Schema(SharedHistorySchema.models)
        let configuration: ModelConfiguration
        if let url, !inMemory {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("WatchHistory", schema: schema,
                isStoredInMemoryOnly: inMemory, groupContainer: .none, cloudKitDatabase: .none)
        }
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
            wateredLog("Watch local store opened; cloud disabled.")
        } catch {
            wateredLog("Watch local store opening failed; no data reset.")
            throw error
        }
    }

    /// Saves captured facts using a fresh context in the supplied history store.
    /// - Parameters:
    ///   - entry: Fully resolved drink with its original identity and snapshot.
    ///   - beforeSave: Test interruption hook after insertion, before the durable commit.
    /// - Throws: Duplicate identity, fetch, save or injected errors. Failed inserts roll back.
    /// - Important: Callers may report success only after this method returns. No Health export occurs.
    func save(_ entry: DrinkEntry, beforeSave: () throws -> Void = {}) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let id = entry.id
        guard try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.id == id })) == 0 else {
            throw StoreError.duplicateEntry
        }
        context.insert(PersistentDrinkEntry(drinkEntry: entry))
        do {
            try beforeSave()
            try context.save()
            wateredLog("Watch local drink saved.")
        } catch {
            context.rollback()
            wateredLog("Watch local drink save failed; insertion rolled back.")
            throw error
        }
    }
}
