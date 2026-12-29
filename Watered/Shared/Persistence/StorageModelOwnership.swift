import SwiftData

/// Explicit model ownership for future native history synchronization.
///
/// These lists classify data; they do not create stores or enable CloudKit. The app uses separate
/// local containers and recoverable save/deletion boundaries.
enum StorageModelOwnership {
    /// History and preferences intended to converge across a person's devices.
    /// Health consent, payloads, retries and acknowledgements must never join this list.
    static var sharedModels: [any PersistentModel.Type] {
        SharedHistorySchema.models
    }

    /// Operational Health state owned exclusively by the device that created it.
    /// These models must remain outside any future CloudKit-backed configuration.
    static var deviceLocalModels: [any PersistentModel.Type] {
        [
            PersistentHealthExport.self,
            PersistentHealthSyncPreference.self
        ]
    }
}
