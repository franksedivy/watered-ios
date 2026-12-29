import Foundation
import SwiftData

/// Owns local sync-preference commits and stages export lifecycle changes without Health I/O.
/// Capture, deletion preparation and purge leave saving and rollback to their caller.
@MainActor
enum HealthExportPersistence {
    static func isEnabled(in context: ModelContext, owner: HealthQueueOwner = .isolated) throws -> Bool {
        guard let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first else { return false }
        return preference.isEnabled && owner.owns(preference.ownerID)
    }

    /// Stages frozen per-type export intents alongside a newly inserted drink.
    /// Reads the committed preference through a fresh context and checks current write grants;
    /// invalid mappings create invalid records, while unknown, zero and ineligible types add no work.
    /// Runs synchronously without permission prompts or Health writes. The caller must commit
    /// the drink and intents together, or roll back the supplied context if capture or saving fails.
    static func capture(_ entry: DrinkEntry, client: any HealthKitClient, in context: ModelContext) throws {
        guard client.queueOwner != .unavailable,
              try isEnabled(in: ModelContext(context.container), owner: client.queueOwner) else { return }
        let eligible = Set(HealthWriteType.allCases.filter { client.authorization(for: $0) == .authorized })
        let results = HealthSampleMapping.resolve(entry, eligibleTypes: eligible)
        for type in HealthWriteType.allCases {
            let job: PersistentHealthExport
            switch results[type] {
            case .sample(let specification):
                job = PersistentHealthExport(entryID: entry.id, type: type,
                    payload: try JSONEncoder().encode(specification))
            case .invalid:
                job = PersistentHealthExport(entryID: entry.id, type: type, payload: nil, invalid: true)
            default: continue
            }
            job.ownerID = client.queueOwner.id
            context.insert(job)
        }
    }

    /// Commits the switch independently of system permission. Never scans old drinks.
    /// Pending context edits are saved before reading the preference, even for an unchanged choice.
    /// Initial save/fetch failures propagate without rollback here. Once the preference is changed,
    /// callback or save failures roll back the context, preserving earlier committed edits.
    static func setEnabled(_ enabled: Bool, in context: ModelContext, at date: Date = Date(),
                           owner: HealthQueueOwner = .isolated, beforeSave: () throws -> Void = {}) throws {
        if context.hasChanges { try context.save() }
        let preference = try context.fetch(FetchDescriptor<PersistentHealthSyncPreference>()).first
            ?? PersistentHealthSyncPreference()
        guard owner != .unavailable else { throw HealthQueueOwner.Failure.unavailable }
        guard preference.isEnabled != enabled || !owner.owns(preference.ownerID) else { return }
        if !owner.owns(preference.ownerID) {
            preference.ownerID = owner.id
            preference.lastSyncAt = nil
            preference.lastSyncSucceeded = nil
            preference.enabledAt = nil
        }
        if preference.modelContext == nil { context.insert(preference) }
        preference.isEnabled = enabled
        if enabled { preference.enabledAt = date }
        do {
            try beforeSave()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Include queued uploads: they may finish while the confirmation is open.
    /// Entries without eligible or possible writes need only local-deletion wording.
    static func needsCleanupNotice(for entryIDs: Set<UUID>, in context: ModelContext,
                                   owner: HealthQueueOwner = .isolated) throws -> Bool {
        guard !entryIDs.isEmpty else { return false }
        return try context.fetch(FetchDescriptor<PersistentHealthExport>()).contains {
            owner.owns($0.ownerID) && entryIDs.contains($0.entryID) && ($0.mayHaveWritten ||
                ($0.operation == "upload" && ["pending", "inFlight", "authorizationBlocked"].contains($0.status)))
        }
    }

    /// Stages cancellation of never-started uploads and cleanup for possibly-written types.
    /// Marks the drink hidden when cleanup is needed; otherwise stages its immediate deletion.
    /// Already-hidden drinks are left unchanged, including existing retry state.
    /// Does not save or perform Health cleanup: the caller owns the atomic commit and rollback
    /// of these mutations before reporting local deletion or updating visible history.
    static func prepareDeletion(_ entry: PersistentDrinkEntry, in context: ModelContext, at date: Date) throws {
        // Repeated deletion/reset must not reopen completed cleanup or reset its backoff.
        guard entry.deletedAt == nil else { return }
        let id = entry.id
        let records = try context.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.entryID == id }))
        var needsCleanup = false
        for record in records {
            if record.mayHaveWritten {
                needsCleanup = true
                record.captureCleanupDetails(from: entry)
                record.operation = "delete"
                record.attemptCount = 0
                record.failureCategory = nil
                // Preserve in-flight state until the outstanding callback settles.
                if record.status != "inFlight" { record.status = "pending" }
                record.nextAttemptAt = nil
            } else {
                context.delete(record)
            }
        }
        if needsCleanup { entry.deletedAt = date } else { context.delete(entry) }
    }

    /// Stages removal of hidden drinks whose remaining export records all acknowledge deletion.
    /// Hidden drinks with no remaining export records are also eligible for purge.
    /// Only the serialized executor calls this, with no outstanding I/O for these records.
    /// The caller owns saving and rollback, committing purge with the final cleanup acknowledgement
    /// or in a recovery transaction for previously completed cleanup. This method does not save.
    static func purgeCompletedDeletions(in context: ModelContext) throws {
        let deleted = try context.fetch(FetchDescriptor<PersistentDrinkEntry>(predicate: #Predicate { $0.deletedAt != nil }))
        for entry in deleted {
            let id = entry.id
            let records = try context.fetch(FetchDescriptor<PersistentHealthExport>(predicate: #Predicate { $0.entryID == id }))
            guard records.allSatisfy({ $0.cleanupFinished }) else { continue }
            for record in records { context.delete(record) }
            context.delete(entry)
        }
    }

}
