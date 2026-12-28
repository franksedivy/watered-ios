import Foundation
import SwiftData
import Testing
@testable import Watered

/// Guards the future sync boundary and the current store's identity during preparation.
@MainActor
struct StorageModelOwnershipTests {
    /// Shared history must exclude every Health model, including newly added local models.
    @Test func sharedSchemaContainsOnlyHistoryAndPreferences() {
        let shared = Set(Schema(StorageModelOwnership.sharedModels).entities.map(\.name))
        let local = Set(Schema(StorageModelOwnership.deviceLocalModels).entities.map(\.name))

        #expect(shared == ["PersistentDrinkEntry", "PersistentAppSettings", "PersistentHydrationGoalChange"])
        #expect(local == ["PersistentHealthExport", "PersistentHealthSyncPreference"])
        #expect(shared.isDisjoint(with: local))
    }

    /// Classification must not move the existing store or omit its device-local Health work.
    // GIVEN the legacy schema and sandbox path,
    // WHEN the disk configuration is inspected without opening the store,
    // THEN the same models remain in Application Support outside CloudKit and App Groups.
    @Test func primaryStoreRetainsLegacySchemaAndLocation() throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: false)
        let expectedURL = support.appendingPathComponent("default.store").standardizedFileURL
        let legacySchema = Schema([
            PersistentDrinkEntry.self,
            PersistentAppSettings.self,
            PersistentHydrationGoalChange.self,
            PersistentHealthExport.self,
            PersistentHealthSyncPreference.self
        ])
        let legacy = ModelConfiguration(schema: legacySchema, groupContainer: .none, cloudKitDatabase: .none)
        let current = PrimaryStoreConfiguration.configuration(inMemory: false)

        #expect(Set(PrimaryStoreConfiguration.schema.entities.map(\.name)) == Set(legacySchema.entities.map(\.name)))
        #expect(current.name == legacy.name)
        #expect(current.url == legacy.url)
        #expect(current.url.standardizedFileURL == expectedURL)
        #expect(!current.isStoredInMemoryOnly)
        #expect(current.cloudKitContainerIdentifier == nil)
        #expect(current.groupAppContainerIdentifier == nil)
    }

    /// Test/preview isolation must remain available without cloud or App Group discovery.
    @Test func inMemoryConfigurationRemainsLocal() {
        let configuration = PrimaryStoreConfiguration.configuration(inMemory: true)

        #expect(configuration.isStoredInMemoryOnly)
        #expect(configuration.cloudKitContainerIdentifier == nil)
        #expect(configuration.groupAppContainerIdentifier == nil)
    }
}
