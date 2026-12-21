import SwiftData

/// Describes the original unnamed app-sandbox store for one-time copying and combined-store tests.
/// Production opens separate local stores through AppStores; this definition preserves the source URL.
@MainActor
enum PrimaryStoreConfiguration {
    /// The original combined schema used to read all five record kinds during the one-time copy.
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
