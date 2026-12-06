import SwiftData

/// Keeps the existing unnamed store in the app sandbox when widget App Groups are enabled.
/// No shared-store discovery, migration, reset or Health export ownership change.
@MainActor
enum PrimaryStoreConfiguration {
    /// The existing combined schema, retained until a separately validated store migration.
    static var schema: Schema {
        Schema(StorageModelOwnership.sharedModels + StorageModelOwnership.deviceLocalModels)
    }

    /// Builds the existing unnamed, local-only app-sandbox configuration.
    ///
    /// - Parameter inMemory: Whether to isolate storage in memory for tests and previews.
    /// - Returns: A configuration with App Group discovery and CloudKit explicitly disabled.
    static func configuration(inMemory: Bool) -> ModelConfiguration {
        ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory,
                           groupContainer: .none, cloudKitDatabase: .none)
    }
}
