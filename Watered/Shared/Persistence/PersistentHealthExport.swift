import Foundation
import SwiftData

/// Device-local work, never a new drink provenance or a CloudKit synchronization record.
@Model
final class PersistentHealthExport {
    /// Stable entry/type sync identifier shared by upload retries and deletion targets.
    @Attribute(.unique) var identity: String
    var ownerID: UUID?
    var entryID: UUID
    var typeID: String
    /// Encoded frozen `HealthSampleSpecification`, reused for uploads without remapping.
    /// Missing or corrupt facts prevent automatic HealthKit deletion. Local history can still be hidden.
    var payload: Data?
    var policyVersion: String
    var syncVersion: Int = 1
    /// A presentation-only notice never enters either queue.
    /// Current work: `upload`, or `delete` when a possibly written sample needs cleanup.
    var operation: String = "upload"
    /// Local badge state. Retries reuse this operation, but cleanup after upload is a new issue.
    var seenIssueOperation: String?
    /// Presentation only. Never cancels work or acknowledges a HealthKit removal.
    var dismissedIssueKey: String?
    /// State of the current operation, not of the drink or permission preference.
    /// The separate-store save boundary uses `awaitingDrink`/`awaitingDrinkInvalid` to
    /// block newly captured work until the local history commit is verified. The worker
    /// must not process these states; recovery alone activates or discards them.
    /// `succeeded` records its acknowledgement once saved; for deletion it permits purge
    /// only when all remaining export records for the hidden drink also acknowledge cleanup.
    var status: String = "pending"
    var attemptCount: Int = 0
    var nextAttemptAt: Date?
    var failureCategory: String?
    /// Set durably before I/O; failure or missing acknowledgement never proves absence.
    var mayHaveWritten: Bool = false
    /// Local display facts for cleanup or a skipped export without a sample.
    var cleanupDrinkName: String?
    var cleanupVolumeML: Double?
    var noticeLoggedAt: Date?

    /// Presentation only. No sample, type or permission is inferred when ownership is unknown.
    init(skipped entry: DrinkEntry, ownerID: UUID) {
        identity = "skipped." + entry.id.uuidString
        entryID = entry.id
        self.ownerID = ownerID
        typeID = ""
        policyVersion = HealthSampleMapping.policyVersion
        operation = "notice"
        status = "skipped"
        cleanupDrinkName = entry.displayName
        cleanupVolumeML = VolumeCalculation.baseValue(from: entry.amount.volume)
        noticeLoggedAt = entry.loggedAt
    }

    /// Copies every stored field for the one-time store split, without remapping or saving.
    /// - Parameter record: The original persisted row, including incomplete or hidden facts.
    init(copying record: PersistentHealthExport) {
        self.ownerID = record.ownerID
        self.identity = record.identity
        self.entryID = record.entryID
        self.typeID = record.typeID
        self.payload = record.payload
        self.policyVersion = record.policyVersion
        self.syncVersion = record.syncVersion
        self.operation = record.operation
        self.seenIssueOperation = record.seenIssueOperation
        self.dismissedIssueKey = record.dismissedIssueKey
        self.status = record.status
        self.attemptCount = record.attemptCount
        self.nextAttemptAt = record.nextAttemptAt
        self.failureCategory = record.failureCategory
        self.mayHaveWritten = record.mayHaveWritten
        self.cleanupDrinkName = record.cleanupDrinkName
        self.cleanupVolumeML = record.cleanupVolumeML
        self.noticeLoggedAt = record.noticeLoggedAt
    }

    /// Creates an upload record with stable identity and the current mapping policy version.
    /// Does not decode or validate the payload, insert into a context, or save.
    /// - Parameters:
    ///   - entryID: The logged drink owning this work.
    ///   - type: The independently exported Health quantity type.
    ///   - payload: Encoded frozen sample values, or nil for an invalid mapping.
    ///   - invalid: Starts in `invalid` with `invalidPayload` failure instead of `pending`;
    ///     this flag records the caller's mapping outcome, not a validation performed here.
    init(entryID: UUID, type: HealthWriteType, payload: Data?, invalid: Bool = false) {
        self.identity = HealthSampleSpecification.syncIdentifier(entryID: entryID, type: type)
        self.entryID = entryID
        self.typeID = type.rawValue
        self.payload = payload
        self.policyVersion = HealthSampleMapping.policyVersion
        if invalid {
            status = "invalid"
            failureCategory = "invalidPayload"
        }
    }
}

/// Absence means disabled. The boundary is audit context, never a query for backfill.
@Model
final class PersistentHealthSyncPreference {
    @Attribute(.unique) var id: String = "healthSync"
    var ownerID: UUID?
    var isEnabled: Bool = false
    var enabledAt: Date?
    /// Nil for existing installations until a local Health request has an acknowledged result.
    var lastSyncAt: Date?
    var lastSyncSucceeded: Bool?

    /// Copies every stored field for the one-time store split, without remapping or saving.
    /// - Parameter record: The original persisted row, including incomplete or hidden facts.
    init(copying record: PersistentHealthSyncPreference) {
        self.ownerID = record.ownerID
        self.id = record.id
        self.isEnabled = record.isEnabled
        self.enabledAt = record.enabledAt
        self.lastSyncAt = record.lastSyncAt
        self.lastSyncSucceeded = record.lastSyncSucceeded
    }

    init() {}
}

extension PersistentHealthExport {
    /// Existing deletion acknowledgements remain terminal. User review never claims a HealthKit removal.
    enum CleanupOutcome: String {
        case confirmed = "succeeded"
        case unconfirmed = "removalUnconfirmed"
        case userResolved
    }

    var cleanupOutcome: CleanupOutcome? {
        operation == "delete" ? CleanupOutcome(rawValue: status) : nil
    }

    var cleanupFinished: Bool {
        cleanupOutcome == .confirmed || cleanupOutcome == .userResolved
    }

    /// Use only frozen facts belonging to this cleanup identity.
    var cleanupSample: HealthSampleSpecification? {
        guard let payload,
              let sample = try? JSONDecoder().decode(HealthSampleSpecification.self, from: payload),
              sample.entryID == entryID, sample.type.rawValue == typeID,
              sample.syncIdentifier == identity else { return nil }
        return sample
    }

    /// Preserve the original drink volume separately from its exported water estimate.
    func captureCleanupDetails(from row: PersistentDrinkEntry?) {
        guard cleanupDrinkName == nil, let row, row.id == entryID,
              let name = row.catalogueDrinkName, !name.isEmpty,
              let unit = LiquidUnit(persistenceIdentifier: row.unitID),
              row.volumeValue.isFinite, row.volumeValue > 0 else { return }
        cleanupDrinkName = name
        cleanupVolumeML = DrinkAmount(value: row.volumeValue, unit: unit).volume.converted(to: .milliliters).value
    }

    func stopCleanup(reason: String) {
        status = CleanupOutcome.unconfirmed.rawValue
        failureCategory = reason
        nextAttemptAt = nil
    }
}
