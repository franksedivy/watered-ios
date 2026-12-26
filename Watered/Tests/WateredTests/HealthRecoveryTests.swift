#if DEBUG
import Foundation
import HealthKit
import SwiftData
import Testing
@testable import Watered

@MainActor
struct HealthRecoveryTests {
    private let day = Date(timeIntervalSince1970: 1_794_686_400)
    private var interval: DateInterval { DateInterval(start: day, duration: 86400) }

    private func spec(_ type: HealthWriteType = .water, date: Date? = nil) -> HealthSampleSpecification {
        let id = UUID()
        return HealthSampleSpecification(entryID: id, type: type, quantity: type == .alcohol ? 0.25 : 20,
            unit: type == .water ? .milliliters : (type == .caffeine ? .milligrams : .count),
            loggedAt: date ?? day, source: .manual, policyVersion: "health-export-v1",
            alcoholPolicyVersion: type == .alcohol ? "alcohol-14g-v1" : nil,
            catalogueVersion: "synthetic", calculationVersion: "original", catalogueSchemaVersion: 6,
            syncIdentifier: HealthSampleSpecification.syncIdentifier(entryID: id, type: type), syncVersion: 1)
    }

    private func selection(_ specs: [HealthSampleSpecification]) -> HealthRecoverySelection {
        HealthRecoverySelection(interval: interval, specifications: specs, excluded: [:])
    }

    private func session(_ specs: [HealthSampleSpecification], client: RecoveryTestClient,
                         acquire: @escaping () -> Bool = { true }, release: @escaping () -> Void = {}) -> HealthRecoverySession {
        HealthRecoverySession(client: client, selection: { _ in selection(specs) }, acquire: acquire, release: release)
    }

    // MARK: - Session Diagnostics

    @Test func explicitOperationsReportOnlyLifecycleWithoutExtraIO() async {
        let client = RecoveryTestClient()
        let snapshot = selection([spec(), spec(.caffeine)])
        var selections = 0
        let model = HealthRecoverySession(client: client, selection: { _ in
            selections += 1
            return snapshot
        }, acquire: { true }, release: {})
        var events: [HealthRecoverySession.Event] = []
        model.logEvent = { events.append($0) }

        model.invalidate()
        model.cancel()
        await model.recover()
        #expect(events.isEmpty && selections == 0 && client.matches == 0 && client.writes.isEmpty)

        await model.preview(interval: interval)
        #expect(events == [.previewStarted, .previewCompleted])
        #expect(selections == 2 && client.matches == 2 && client.writes.isEmpty)
        await model.recover()
        #expect(events == [.previewStarted, .previewCompleted, .recoveryStarted, .recoveryCompleted])
        // Initial and final validation plus two validations per item. No diagnostic reads.
        #expect(selections == 8 && client.matches == 8 && client.writes.count == 2)
    }

    @Test func previewCancellationAndFailureHaveSingleGenericOutcomes() async {
        let client = RecoveryTestClient()
        let item = spec()
        let model = session([item], client: client)
        var events: [HealthRecoverySession.Event] = []
        model.logEvent = { events.append($0) }
        client.afterMatch = { model.cancel() }
        await model.preview(interval: interval)
        #expect(events == [.previewStarted, .previewCancelled])
        client.afterMatch = nil
        client.failures[item.syncIdentifier] = .authorization
        await model.preview(interval: interval)
        #expect(events == [.previewStarted, .previewCancelled, .previewStarted, .previewFailed])
        #expect(client.matches == 2 && client.writes.isEmpty)
    }

    // MARK: - Preview and Recovery

    @Test func previewDoesNotWriteAndMixedRecoveryPreservesOriginalsAndControls() async {
        let specs = HealthWriteType.allCases.map { spec($0) }
        let control = spec()
        let client = RecoveryTestClient()
        client.existing = [specs[1].syncIdentifier: specs[1], control.syncIdentifier: control]
        let model = session(specs, client: client)
        await model.preview(interval: interval)
        #expect(model.plan?.missing == 2)
        #expect(model.plan?.existing == 1)
        #expect(client.writes.isEmpty)
        await model.recover()
        #expect(model.result?.completed == true)
        #expect(model.result?.saved == 2)
        #expect(model.result?.skipped == 1)
        #expect(model.result?.verified == 3)
        #expect(client.writes == [specs[0], specs[2]])
        #expect(client.existing[control.syncIdentifier] == control)
        #expect(model.plan == nil)
        await model.preview(interval: interval)
        await model.recover()
        #expect(model.result?.saved == 0)
        #expect(model.result?.skipped == 3)
        #expect(client.writes.count == 2)
    }

    @Test(arguments: [HealthRecoveryFailure.authorization, .query, .duplicate, .conflict, .unavailable])
    func failedPreflightNeverWrites(failure: HealthRecoveryFailure) async {
        let specs = [spec(), spec(.caffeine)]
        let client = RecoveryTestClient()
        let model = session(specs, client: client)
        await model.preview(interval: interval)
        var events: [HealthRecoverySession.Event] = []
        model.logEvent = { events.append($0) }
        client.failures[specs[1].syncIdentifier] = failure
        await model.recover()
        #expect(events == [.recoveryStarted, .recoveryFailed])
        #expect(model.error == failure)
        #expect(model.result?.failed == 1)
        #expect(client.writes.isEmpty)
    }

    @Test func uncertainWriteIsFoundAndSkippedOnRetry() async {
        let specs = [spec(), spec(.alcohol)]
        let client = RecoveryTestClient()
        let model = session(specs, client: client)
        await model.preview(interval: interval)
        client.failAfterSaving = true
        await model.recover()
        #expect(model.error == .save)
        #expect(client.existing.count == 1)
        #expect(model.result?.completed == false)
        client.failAfterSaving = false
        await model.preview(interval: interval)
        await model.recover()
        #expect(model.result?.completed == true)
        #expect(model.result?.skipped == 1)
        #expect(model.result?.saved == 1)
        #expect(client.writes.count == 2)
    }

    @Test func cancellationPreservesPartialProgressAndReleasesWorker() async {
        let specs = [spec(), spec(.caffeine)]
        let client = RecoveryTestClient()
        var released = 0
        let model = session(specs, client: client, release: { released += 1 })
        await model.preview(interval: interval)
        var events: [HealthRecoverySession.Event] = []
        model.logEvent = { events.append($0) }
        client.afterSave = { model.cancel() }
        await model.recover()
        #expect(events == [.recoveryStarted, .recoveryCancelled])
        #expect(model.error == .cancelled)
        #expect(model.result?.saved == 1)
        #expect(model.result?.completed == false)
        #expect(released == 1)
        #expect(client.writes.count == 1)
    }

    @Test func changedSelectionDuringLookupStopsBeforeWrite() async {
        let original = selection([spec()])
        var current = original
        let client = RecoveryTestClient()
        let model = HealthRecoverySession(client: client, selection: { _ in current }, acquire: { true }, release: {})
        await model.preview(interval: interval)
        client.afterMatch = { current = HealthRecoverySelection(interval: original.interval, specifications: [], excluded: [:]) }
        await model.recover()
        #expect(model.error == .selectionChanged)
        #expect(client.writes.isEmpty)
    }

    @Test func noConfirmationNoWritesAndBusyWorkerRetainsPreview() async {
        let client = RecoveryTestClient()
        let model = session([spec()], client: client, acquire: { false })
        var events: [HealthRecoverySession.Event] = []
        model.logEvent = { events.append($0) }
        await model.recover()
        #expect(client.writes.isEmpty)
        await model.preview(interval: interval)
        await model.recover()
        #expect(events == [.previewStarted, .previewCompleted, .recoveryStarted, .recoveryFailed])
        #expect(model.error == .busy)
        #expect(model.plan != nil)
        #expect(client.writes.isEmpty)
    }

    @Test func failureDuringFinalVerificationIsNotSuccess() async {
        let client = RecoveryTestClient()
        let original = spec()
        let model = session([original], client: client)
        await model.preview(interval: interval)
        client.afterSave = { client.existing.removeAll() }
        await model.recover()
        #expect(model.result?.saved == 1)
        #expect(model.result?.completed == false)
        #expect(model.error == .verification)
    }

    @Test func adapterValidatesFrozenValuesWithoutOpeningHealth() throws {
        for type in HealthWriteType.allCases {
            let original = spec(type)
            let sample = try HealthSampleFactory.makeSample(from: original)
            try AppleHealthRecoveryClient.validate(sample, against: original)
            let other = spec(type)
            #expect(throws: HealthRecoveryFailure.conflict) {
                try AppleHealthRecoveryClient.validate(sample, against: other)
            }
        }
    }

    @Test func selectionExcludesIneligibleRecordsAndKeepsLocalDatabaseUnchanged() async throws {
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        let preference = PersistentHealthSyncPreference()
        preference.isEnabled = false
        context.insert(preference)
        var eligible: [HealthSampleSpecification] = []
        for (index, date) in [day, day, day, day, day, day, day.addingTimeInterval(86400)].enumerated() {
            let drink = DrinkEntry(amount: .init(value: 200, unit: .milliliters), date: date,
                catalogueSnapshot: .init(drinkID: "synthetic", drinkName: "Synthetic", caffeineVariant: .regular,
                    shotCount: nil, hydrationContribution: 150, caffeineAmount: nil,
                    catalogueVersion: "synthetic", calculationVersion: "original", catalogueSchemaVersion: 6,
                    waterAmount: 150, alcoholABV: nil))
            let row = PersistentDrinkEntry(drinkEntry: drink)
            let original = HealthSampleSpecification(entryID: drink.id, type: .water, quantity: 150, unit: .milliliters,
                loggedAt: date, source: .manual, policyVersion: "health-export-v1", alcoholPolicyVersion: nil,
                catalogueVersion: "synthetic", calculationVersion: "original", catalogueSchemaVersion: nil,
                syncIdentifier: HealthSampleSpecification.syncIdentifier(entryID: drink.id, type: .water), syncVersion: 1)
            let export = PersistentHealthExport(entryID: drink.id, type: .water, payload: try JSONEncoder().encode(original))
            export.status = "succeeded"
            export.mayHaveWritten = true
            switch index {
            case 0: eligible.append(original)
            case 1: export.status = "pending"
            case 2: export.operation = "delete"
            case 3: export.payload = Data("invalid".utf8)
            case 4: row.deletedAt = day
            case 5: export.syncVersion = 2
            default: break
            }
            context.insert(row)
            context.insert(export)
        }
        try context.save()
        let snapshot = try HealthRecoverySelectionReader.read(in: container, interval: interval)
        #expect(snapshot.specifications == eligible)
        #expect(snapshot.excluded[.outsideRange] == 1)
        #expect(snapshot.excluded[.notAcknowledged] == 2)
        #expect(snapshot.excluded[.invalid] == 2)
        #expect(snapshot.excluded[.missingDrink] == 1)
        let before = try context.fetch(FetchDescriptor<PersistentHealthExport>()).map { ($0.identity, $0.operation, $0.status, $0.payload) }
        let client = RecoveryTestClient()
        let model = HealthRecoverySession(client: client,
            selection: { try HealthRecoverySelectionReader.read(in: container, interval: $0) }, acquire: { true }, release: {})
        await model.preview(interval: interval)
        await model.recover()
        #expect(model.result?.completed == true)
        let after = try ModelContext(container).fetch(FetchDescriptor<PersistentHealthExport>())
        #expect(after.count == before.count)
        for (identity, operation, status, payload) in before {
            let row = try #require(after.first { $0.identity == identity })
            #expect(row.operation == operation && row.status == status && row.payload == payload)
        }
        #expect(try !HealthExportPersistence.isEnabled(in: ModelContext(container)))
        #expect(try context.fetchCount(FetchDescriptor<PersistentDrinkEntry>()) == 7)
    }

    @Test func recoveryGateDefersOrdinaryWorkerWithoutChangingPreference() async throws {
        let schema = Schema([PersistentDrinkEntry.self, PersistentHealthExport.self, PersistentHealthSyncPreference.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let worker = HealthExportCoordinator(client: FakeHealthKitClient())
        worker.attach(to: container)
        #expect(worker.beginRecovery())
        #expect(!worker.beginRecovery())
        let revision = worker.progressRevision
        await worker.process()
        #expect(worker.progressRevision == revision)
        worker.endRecovery()
        await worker.process()
        #expect(worker.progressRevision == revision + 1)
        #expect(try !HealthExportPersistence.isEnabled(in: ModelContext(container)))
    }
}

@MainActor
private final class RecoveryTestClient: HealthRecoveryClient {
    var existing: [String: HealthSampleSpecification] = [:]
    var failures: [String: HealthRecoveryFailure] = [:]
    var matches = 0
    var writes: [HealthSampleSpecification] = []
    var failAfterSaving = false
    var afterSave: (() -> Void)?
    var afterMatch: (() -> Void)?

    func match(_ spec: HealthSampleSpecification) async throws -> HealthRecoveryMatch {
        matches += 1
        if let failure = failures[spec.syncIdentifier] { throw failure }
        defer { afterMatch?() }
        if let sample = existing[spec.syncIdentifier] {
            guard sample == spec else { throw HealthRecoveryFailure.conflict }
            return .matching
        }
        return .missing
    }

    func save(_ spec: HealthSampleSpecification) async throws {
        writes.append(spec)
        existing[spec.syncIdentifier] = spec
        afterSave?()
        if failAfterSaving { throw HealthRecoveryFailure.save }
    }
}
#endif
