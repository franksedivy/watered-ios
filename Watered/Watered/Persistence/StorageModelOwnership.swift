import SwiftData

/// Explicit model ownership for future native history synchronization.
///
/// These lists classify data; they do not create stores or enable CloudKit. The current
/// primary store still contains both groups so drink and Health-intent saves remain atomic.
enum StorageModelOwnership {
    /// History and preferences intended to converge across a person's devices.
    /// Health consent, payloads, retries and acknowledgements must never join this list.
    static var sharedModels: [any PersistentModel.Type] {
        [
            PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            PersistentHydrationGoalChange.self
        ]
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
