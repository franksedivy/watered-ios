import Foundation
import SwiftData
@main struct Audit {
 static func main() {
  let schema = Schema([PersistentAppSettings.self, PersistentHydrationGoalChange.self, PersistentDrinkEntry.self])
  for entity in schema.entities.sorted(by: { $0.name < $1.name }) {
   print(entity.name)
   for p in entity.properties.sorted(by: { $0.name < $1.name }) {
    if let a = p as? Schema.Attribute { print("  \(a.name): optional=\(a.isOptional), default=\(a.defaultValue == nil ? "absent" : "present")") }
   }
  }
 }
}
