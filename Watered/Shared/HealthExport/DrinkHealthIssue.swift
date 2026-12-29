import Foundation
import SwiftData
import Observation

/// Per-type upload problems or a drink-level notice when eligibility could not be established.
enum DrinkHealthIssue: Equatable {
    case permission, failed, retrying, paused

    var message: String {
        switch self {
        case .permission: "Allow Watered to write this data in Apple Health."
        case .failed: "Watered couldn’t send this estimate to Apple Health."
        case .retrying: "Couldn’t send this estimate. Watered will try again."
        case .paused: "Turn on Sync with Apple Health to resume retries."
        }
    }

    static let skippedMessage = "Watered couldn’t verify Apple Health sync when this drink was logged. It won’t be sent automatically."

    /// An empty type map represents a skipped drink with no known eligible types.
    typealias ByDrink = [UUID: [HealthWriteType: DrinkHealthIssue]]

    /// Read committed local work once for the list and its open detail page.
    @MainActor static func read(from container: ModelContainer, owner: HealthQueueOwner = .isolated) throws -> ByDrink {
        let context = ModelContext(container)
        let enabled = try HealthExportPersistence.isEnabled(in: context, owner: owner)
        let jobs = try context.fetch(FetchDescriptor<PersistentHealthExport>(predicate: uploadIssuePredicate))
        var issues = ByDrink()
        for job in jobs where owner.owns(job.ownerID) && job.dismissedIssueKey != issueKey(job) {
            if job.operation == "notice" { issues[job.entryID] = [:]; continue }
            guard let type = HealthWriteType(rawValue: job.typeID),
                  let issue = uploadIssue(job, enabled: enabled) else { continue }
            issues[job.entryID, default: [:]][type] = issue
        }
        return issues
    }

    static let uploadIssuePredicate = #Predicate<PersistentHealthExport> {
        $0.operation == "notice" || $0.operation == "upload" && ($0.status == "invalid" || $0.status == "authorizationBlocked" ||
            ($0.status == "pending" && $0.failureCategory != nil))
    }

    /// Repeated attempts for the same problem stay hidden. Permission changes and
    /// a subsequent deletion can still require different action for the same type.
    static func issueKey(_ job: PersistentHealthExport) -> String {
        switch job.status {
        case "authorizationBlocked", "invalid", "removalUnconfirmed": return job.operation + "." + job.status
        default: return job.operation
        }
    }

    static func requiresReview(_ job: PersistentHealthExport) -> Bool {
        guard job.operation == "delete", !job.cleanupFinished else { return false }
        switch job.status {
        case "authorizationBlocked", "invalid", "removalUnconfirmed": return true
        case "pending": return job.failureCategory != nil
        default: return false
        }
    }

    static func uploadIssue(_ job: PersistentHealthExport, enabled: Bool) -> DrinkHealthIssue? {
        guard job.operation == "upload" else { return nil }
        switch job.status {
        case "authorizationBlocked": return .permission
        case "invalid": return .failed
        case "pending" where job.failureCategory != nil: return enabled ? .retrying : .paused
        default: return nil
        }
    }
}

/// One value snapshot for the badge and list. Never observe live SwiftData rows during navigation.
@MainActor @Observable
final class HealthIssueRecords {
    struct Item: Equatable {
        let identity: String
        let entryID: UUID
        let typeID: String
        let sample: HealthSampleSpecification?
        let noticeLoggedAt: Date?
        let drinkName: String?
        let volumeML: Double?
        let unread: Bool
        let key: String
        let needsPermission: Bool
        let canRetry: Bool
        let canDismiss: Bool
        let message: String
    }

    private var owner: HealthQueueOwner = .isolated
    private(set) var records: [Item] = []
    private(set) var pendingRemovals = 0
    var affectedCount: Int { Set(records.map(\.entryID)).count }
    var unreadCount: Int { Set(records.filter(\.unread).map(\.entryID)).count }

    /// Only entering the issues list marks its snapshot as seen. Use a fresh local context
    /// so recording a visit cannot commit unrelated edits or change retry eligibility.
    func refresh(in context: ModelContext, markSeen: Bool = false, owner: HealthQueueOwner = .isolated) throws {
        self.owner = owner
        let enabled = try HealthExportPersistence.isEnabled(in: context, owner: owner)
        let uploads = try context.fetch(FetchDescriptor<PersistentHealthExport>(
            predicate: DrinkHealthIssue.uploadIssuePredicate, sortBy: [SortDescriptor(\.identity)]))
        let deletions = try context.fetch(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { $0.operation == "delete" }, sortBy: [SortDescriptor(\.identity)]))
        let jobs = (uploads + deletions.filter { DrinkHealthIssue.requiresReview($0) })
            .filter { owner.owns($0.ownerID) && $0.dismissedIssueKey != DrinkHealthIssue.issueKey($0) }
        if markSeen {
            for job in jobs where job.seenIssueOperation != DrinkHealthIssue.issueKey(job) {
                job.seenIssueOperation = DrinkHealthIssue.issueKey(job)
            }
            if context.hasChanges { try context.save() }
        }
        let snapshot = jobs.map { job in
            let canRetry = (job.status == "pending" && (job.operation == "delete" || enabled))
                || (job.cleanupOutcome == .unconfirmed && job.failureCategory == "unconfirmedRemoval")
            return Item(identity: job.identity, entryID: job.entryID, typeID: job.typeID,
                 sample: job.cleanupSample, noticeLoggedAt: job.noticeLoggedAt,
                 drinkName: job.cleanupDrinkName, volumeML: job.cleanupVolumeML,
                 unread: job.seenIssueOperation != DrinkHealthIssue.issueKey(job),
                 key: DrinkHealthIssue.issueKey(job),
                 needsPermission: job.status == "authorizationBlocked",
                 canRetry: canRetry, canDismiss: !canRetry || job.attemptCount >= 2,
                 message: message(for: job, enabled: enabled))
        }
        pendingRemovals = deletions.filter {
            owner.owns($0.ownerID) && !$0.cleanupFinished && !DrinkHealthIssue.requiresReview($0)
        }.count
        if snapshot != records { records = snapshot }
    }

    /// Hide only the displayed problems. A stale row cannot dismiss newly arrived
    /// types, a later cleanup or a permission problem that replaced a temporary error.
    func dismiss(_ items: [Item], in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let ids = items.map(\.identity)
        let jobs = try context.fetch(FetchDescriptor<PersistentHealthExport>(
            predicate: #Predicate { ids.contains($0.identity) }))
        for job in jobs where owner.owns(job.ownerID) {
            let key = DrinkHealthIssue.issueKey(job)
            guard items.contains(where: { $0.identity == job.identity && $0.key == key }) else { continue }
            if job.operation == "notice" {
                context.delete(job)
                continue
            }
            guard DrinkHealthIssue.requiresReview(job) ||
                    DrinkHealthIssue.uploadIssue(job, enabled: true) != nil else { continue }
            job.dismissedIssueKey = key
        }
        try context.save()
        try refresh(in: ModelContext(container), owner: owner)
    }

    private func message(for job: PersistentHealthExport, enabled: Bool) -> String {
        if job.operation == "notice" { return DrinkHealthIssue.skippedMessage }
        let type = HealthWriteType(rawValue: job.typeID)?.displayName.lowercased() ?? "this estimate"
        if job.status == "authorizationBlocked" {
            return job.operation == "delete"
                ? "Watered needs permission to remove \(type) from Apple Health."
                : "Watered needs permission to save \(type) to Apple Health."
        }
        if job.operation == "delete" {
            return job.status == "pending"
                ? "Watered couldn’t remove this drink from Apple Health. It will try again automatically."
                : "Watered can’t confirm removal from Apple Health."
        }
        if job.failureCategory == "outsideQueryWindow" {
            return "This estimate is too old to sync from this Watch."
        }
        if job.status == "invalid" { return DrinkHealthIssue.failed.message }
        if !enabled { return DrinkHealthIssue.paused.message }
        return job.attemptCount >= 2
            ? "Watered still couldn’t save this drink to Apple Health. It will keep trying even if you dismiss this issue."
            : "Watered couldn’t save this drink to Apple Health. It will try again automatically."
    }
}

// MARK: - Health Labels

extension HealthWriteType {
    /// User-facing quantity label; persisted type identifiers remain unchanged.
    var displayName: String {
        switch self {
        case .water: "Water"
        case .caffeine: "Caffeine"
        case .alcohol: "Alcoholic beverages"
        }
    }
}


extension HealthSampleSpecification.Unit {
    var label: String {
        switch self {
        case .milliliters: "ml"
        case .milligrams: "mg"
        case .count: "drinks"
        }
    }
}
