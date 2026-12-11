#if DEBUG && !os(watchOS)
import Foundation
import SwiftData

/// Stages exactly one synthetic copy in a separate store before it can import existing cloud rows.
@MainActor
enum SyntheticMigrationSender {
    static let configurationName = "SyntheticMigrationSender"
    enum Failure: Error { case invalidFixture, incompleteSender }

    /// Publishes one cloud-disabled sender database, or resumes a previously published sender.
    /// - Parameters:
    ///   - source: Retained synthetic migration source, opened read-only by the app.
    ///   - directory: Dedicated destination for one variant of the fixture.
    ///   - marked: Whether the new row carries a deletion marker.
    /// - Returns: The original logical drink UUID.
    /// - Throws: Fixture validation, filesystem or persistence errors.
    static func prepare(from source: ModelContainer, at directory: URL, marked: Bool) throws -> UUID {
        let sourceContext = ModelContext(source)
        let rows = try sourceContext.fetch(FetchDescriptor<PersistentDrinkEntry>())
        guard rows.count == 1, let original = rows.first, original.volumeValue == 451,
              original.catalogueDrinkName == "Synthetic migration water",
              original.catalogueVersion == "migration-fixture", original.deletedAt == nil else {
            throw Failure.invalidFixture
        }
        return try stage(original, at: directory, marked: marked)
    }

    /// Stages the marked overlap from the dedicated delayed-import rehearsal source.
    static func prepareMarkedStartupOverlap(from source: ModelContainer, at directory: URL) throws -> UUID {
        let context = ModelContext(source)
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>()).filter {
            $0.catalogueVersion == "existing-install-overlap" && $0.volumeValue == 619
        }
        guard rows.count == 1, let original = rows.first, original.deletedAt == nil else {
            throw Failure.invalidFixture
        }
        return try stage(original, at: directory, marked: true)
    }

    private static func stage(_ original: PersistentDrinkEntry, at directory: URL, marked: Bool) throws -> UUID {
        let id = original.id
        let files = FileManager.default
        let storeName = "history.store"
        if files.fileExists(atPath: directory.path) {
            guard files.fileExists(atPath: directory.appendingPathComponent(storeName).path) else {
                throw Failure.incompleteSender
            }
            return id
        }

        let staging = directory.deletingLastPathComponent()
            .appendingPathComponent("Watered-migration-sender-" + UUID().uuidString)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        let schema = Schema(SharedHistorySchema.models)
        try autoreleasepool {
            let sender = try ModelContainer(for: schema, configurations: ModelConfiguration(
                configurationName, schema: schema, url: staging.appendingPathComponent(storeName),
                cloudKitDatabase: .none))
            let context = ModelContext(sender)
            let copy = PersistentDrinkEntry(copying: original)
            if marked { copy.deletedAt = .now }
            context.insert(copy)
            try context.save()
        }
        try files.moveItem(at: staging, to: directory)
        return id
    }
}
#endif
