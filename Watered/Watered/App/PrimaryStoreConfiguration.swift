import SwiftData

/// Keeps the existing unnamed store in the app sandbox when widget App Groups are enabled.
/// No shared-store discovery, migration, reset or Health export ownership change.
@MainActor
enum PrimaryStoreConfiguration {
    static var schema: Schema {
        Schema([
            PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            PersistentHydrationGoalChange.self,
            PersistentHealthExport.self,
            PersistentHealthSyncPreference.self
        ])
    }

    static func configuration(inMemory: Bool) -> ModelConfiguration {
        ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory,
                           groupContainer: .none, cloudKitDatabase: .none)
    }
}
