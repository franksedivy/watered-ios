import Foundation
import SwiftData
import Testing
@testable import Watered

/// Verifies presentation boundaries using synthetic records and an isolated store.
@MainActor
struct HealthExportStatusTests {
    // GIVEN mixed upload and cleanup states
    // WHEN Stats and Syncing issues refresh across preference and job changes
    // THEN Stats flags affected uploads and the issue list groups actionable failures by drink
    @Test func statsShowsOnlyAffectedDrinksAndUploadTypes() throws {
        let schema = Schema([PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let coffee = UUID()
        let water = UUID()
        func insert(_ id: UUID, _ type: HealthWriteType, _ status: String,
                    failure: String? = nil, operation: String = "upload") {
            let job = PersistentHealthExport(entryID: id, type: type, payload: nil)
            job.status = status
            job.failureCategory = failure
            job.operation = operation
            context.insert(job)
        }
        insert(coffee, .water, "succeeded")
        insert(coffee, .caffeine, "authorizationBlocked")
        insert(water, .water, "pending", failure: "temporary")
        insert(water, .alcohol, "invalid")
        insert(UUID(), .water, "pending")
        insert(UUID(), .water, "inFlight")
        for status in ["pending", "inFlight", "succeeded", "userResolved"] {
            insert(UUID(), .water, status, failure: status == "pending" ? nil : "temporary", operation: "delete")
        }
        let blocked = UUID()
        for (type, status) in zip(HealthWriteType.allCases, ["invalid", "authorizationBlocked", "removalUnconfirmed"]) {
            insert(blocked, type, status, operation: "delete")
        }
        let retry = UUID()
        insert(retry, .water, "pending", failure: "temporary", operation: "delete")
        try context.save()
        let issues = HealthIssueRecords()
        try issues.refresh(in: ModelContext(container))
        #expect(issues.unreadCount == 4)
        #expect(issues.records.filter { $0.entryID == blocked }.count == 3)
        #expect(issues.records.contains { $0.entryID == retry && $0.canRetry })
        let initial = issues.records
        try issues.refresh(in: ModelContext(container))
        #expect(issues.records == initial)
        let paused = try DrinkHealthIssue.read(from: container)
        #expect(paused.count == 2)
        #expect(paused[coffee] == [.caffeine: .permission])
        #expect(paused[water] == [.water: .paused, .alcohol: .failed])
        try HealthExportPersistence.setEnabled(true, in: context)
        let enabled = try DrinkHealthIssue.read(from: container)
        #expect(enabled[water]?[.water] == .retrying)
        let jobs = try context.fetch(FetchDescriptor<PersistentHealthExport>())
        for job in jobs where job.entryID == coffee { job.status = "succeeded" }
        try context.save()
        let resolved = try DrinkHealthIssue.read(from: container)
        #expect(resolved[coffee] == nil)
        try issues.refresh(in: ModelContext(container))
        #expect(issues.unreadCount == 3)
        #expect(!issues.records.contains { $0.entryID == coffee })
    }

    // GIVEN mixed upload and deletion records with sync enabled or disabled,
    // THEN per-type upload counts exclude cleanup and paused wording preserves sent acknowledgements.
    @Test func independentOutcomesExcludeCleanupAndPreserveSentWhileDisabled() {
        func record(_ type: HealthWriteType, _ status: String, operation: String = "upload", failure: String? = nil) -> PersistentHealthExport {
            let record = PersistentHealthExport(entryID: UUID(), type: type, payload: nil)
            record.status = status
            record.operation = operation
            record.failureCategory = failure
            return record
        }
        let records = [record(.water, "succeeded"), record(.water, "pending"),
                       record(.water, "inFlight"), record(.water, "authorizationBlocked"),
                       record(.water, "pending", failure: "temporary"), record(.water, "invalid"),
                       record(.water, "succeeded", operation: "delete"), record(.caffeine, "succeeded")]
        let water = HealthExportStatus(records: records, type: .water)
        #expect(water.sent == 1)
        #expect(water.pending == 2)
        #expect(water.blocked == 1)
        #expect(water.failed == 1)
        #expect(water.invalid == 1)
        #expect(water.message(enabled: false).contains("Sent to Apple Health: 1"))
        #expect(water.message(enabled: false).contains("Paused: 2"))
        #expect(water.message(enabled: false).contains("Retry paused: 1"))
        #expect(water.message(enabled: true).contains("Waiting to retry: 1"))
        #expect(HealthExportStatus(records: records, type: .alcohol).message(enabled: true) == "No eligible exports")
    }

    // GIVEN repeated on/off preference actions with unavailable Health types,
    // THEN only committed off-to-on transitions emit an event, after the enabled preference is readable.
    @Test func enablementAnalyticsFollowCommittedTransitionsOnly() throws {
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let coordinator = HealthExportCoordinator(client: FakeHealthKitClient())
        coordinator.attach(to: container)
        let analytics = HealthPreferenceAnalyticsRecorder()
        var savedPreferences: [Bool?] = []
        analytics.onTrack = {
            savedPreferences.append(try? HealthExportPersistence.isEnabled(in: ModelContext(container)))
        }
        try coordinator.setEnabled(false, analytics: analytics)
        try coordinator.setEnabled(true, analytics: analytics)
        try coordinator.setEnabled(true, analytics: analytics)
        try coordinator.setEnabled(false, analytics: analytics)
        #expect(analytics.events == [.appleHealthSyncEnabled])
        try coordinator.setEnabled(true, analytics: analytics)
        #expect(analytics.events == [.appleHealthSyncEnabled, .appleHealthSyncEnabled])
        #expect(savedPreferences == [true, true])
    }

    // GIVEN a disabled preference and a failing save,
    // WHEN enablement fails, succeeds on retry and is followed by a failed opt-out,
    // THEN only the committed change emits an event and no action requests permission.
    @Test func preferenceFailuresPreserveCommittedStateAndRetryEmitsOnce() throws {
        enum Failure: Error { case save }
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        var shouldFail = true
        let client = FakeHealthKitClient(statuses: [.water: .authorized])
        let coordinator = HealthExportCoordinator(client: client, beforeSave: {
            if shouldFail { throw Failure.save }
        })
        coordinator.attach(to: container)
        let analytics = HealthPreferenceAnalyticsRecorder()
        #expect(throws: Failure.self) { try coordinator.setEnabled(true, analytics: analytics) }
        #expect(analytics.events.isEmpty)
        #expect(try !HealthExportPersistence.isEnabled(in: ModelContext(container)))
        shouldFail = false
        try coordinator.setEnabled(true, analytics: analytics)
        #expect(analytics.events == [.appleHealthSyncEnabled])
        #expect(try HealthExportPersistence.isEnabled(in: ModelContext(container)))

        shouldFail = true
        #expect(throws: Failure.self) { try coordinator.setEnabled(false, analytics: analytics) }
        #expect(try HealthExportPersistence.isEnabled(in: ModelContext(container)))
        #expect(analytics.events == [.appleHealthSyncEnabled])
        #expect(client.requestCount == 0)
    }

    // GIVEN a coordinator attached to an empty isolated store,
    // THEN a completed processing pass advances the presentation revision and clears its processing state.
    @Test func completedPassAdvancesPresentationRevision() async throws {
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let coordinator = HealthExportCoordinator(client: FakeHealthKitClient())
        coordinator.attach(to: container)
        let revision = coordinator.progressRevision
        await coordinator.process()
        #expect(coordinator.progressRevision > revision)
        #expect(!coordinator.isProcessing)
    }

    // GIVEN Health UI fixture arguments with and without isolated storage,
    // THEN only isolated Debug launches select a fake scenario and Release ignores it.
    @Test func fakeHealthScenarioRequiresIsolation() {
        #expect(AppLaunchConfiguration(arguments: ["-uiTestingHealth=denied"]).healthTestScenario == nil)
        #if DEBUG
        #expect(AppLaunchConfiguration(arguments: ["-uiTestingInMemory", "-uiTestingHealth=denied"]).healthTestScenario == "denied")
        #else
        #expect(AppLaunchConfiguration(arguments: ["-uiTestingInMemory", "-uiTestingHealth=denied"]).healthTestScenario == nil)
        #endif
    }
}

/// Captures typed interaction events in tests; no logger or production transport is involved.
@MainActor
final class HealthPreferenceAnalyticsRecorder: AnalyticsClient {
    var events: [AnalyticsEvent] = []
    var onTrack: (() -> Void)?

    func track(_ event: AnalyticsEvent) {
        events.append(event)
        onTrack?()
    }
}
