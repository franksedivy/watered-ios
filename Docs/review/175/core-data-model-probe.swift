import Foundation
import CoreData
import SwiftData

/// Metadata-only executable: creates no container, persistent store or CloudKit connection.
@main struct GeneratedModelProbe {
    @MainActor static func main() throws {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: SharedHistorySchema.models) else {
            fatalError("Generated model unavailable")
        }
        #if os(watchOS)
        print("platform=watchOS")
        #elseif os(iOS)
        print("platform=iOS")
        #else
        print("platform=other")
        #endif
        print("os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
        print("entities=\(model.entities.count)")
        for entity in model.entities.sorted(by: { ($0.name ?? "") < ($1.name ?? "") }) {
            print("entity=\(entity.name ?? "unnamed") constraints=\(entity.uniquenessConstraints.count) relationships=\(entity.relationshipsByName.count)")
            for attribute in entity.attributesByName.values.sorted(by: { $0.name < $1.name }) {
                print("  \(attribute.name) type=\(attribute.attributeType.rawValue) optional=\(attribute.isOptional) default=\(attribute.defaultValue == nil ? "absent" : "present") transient=\(attribute.isTransient)")
            }
        }
        print("Inspection complete; no stores opened, no cloud initialized.")
    }
}
