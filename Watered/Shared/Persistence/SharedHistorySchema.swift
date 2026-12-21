import SwiftData

/// Identical history model membership on iPhone and Watch, with no Health dependencies.
enum SharedHistorySchema {
    nonisolated static let containerIdentifier = "iCloud.com.franksedivy.wateredapp-ios"

    nonisolated static var models: [any PersistentModel.Type] {
        [PersistentDrinkEntry.self, PersistentAppSettings.self, PersistentHydrationGoalChange.self]
    }

    /// Screens generated metadata without opening or initializing a CloudKit environment.
    /// - Returns: True when every property is an attribute with a default or optional value.
    ///   This is a local compatibility check, not proof of CloudKit acceptance.
    static func hasCompatibleDefaults() -> Bool {
        Schema(models).entities.allSatisfy { entity in
            entity.properties.allSatisfy { property in
                guard let attribute = property as? Schema.Attribute else { return false }
                return attribute.isOptional || attribute.defaultValue != nil
            }
        }
    }
}
