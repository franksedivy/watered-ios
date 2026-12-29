import Foundation
import HealthKit
import Testing
import SwiftData
@testable import Watered

@MainActor
struct HealthAuthorizationTests {
    // GIVEN a user-requested authorization with mixed per-type results from a store spy,
    // THEN only the three reviewed write types are requested and completion preserves the actual grants.
    @Test func requestUsesOnlyReviewedWriteTypesAndDoesNotInferGrants() async throws {
        let store = AuthorizationStoreSpy()
        store.statuses = [
            HKQuantityTypeIdentifier.dietaryWater.rawValue: .sharingAuthorized,
            HKQuantityTypeIdentifier.dietaryCaffeine.rawValue: .sharingDenied
        ]
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        await controller.requestAuthorizationFromUserAction()
        await controller.refreshAuthorization().value
        #expect(store.shared == Set([
            HKQuantityType(.dietaryWater), HKQuantityType(.dietaryCaffeine),
            HKQuantityType(.numberOfAlcoholicBeverages)
        ]))
        #expect(store.read.isEmpty)
        #expect(controller.statuses[.water] == .authorized)
        #expect(controller.statuses[.caffeine] == .denied)
        #expect(controller.statuses[.alcohol] == .notDetermined)
        #expect(controller.requestError == nil)
    }

    // GIVEN Health unavailable during refresh and a user authorization action,
    // THEN the controller reports unavailability without querying grants or requesting access.
    @Test func unavailableNeverAccessesStoreOrPrompts() async {
        let store = AuthorizationStoreSpy()
        store.isAvailable = false
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        await controller.refreshAuthorization().value
        await controller.requestAuthorizationFromUserAction()
        await controller.refreshAuthorization().value
        #expect(store.requestCount == 0)
        #expect(store.statusCount == 0)
        #expect(controller.requestError == .unavailable)
        #expect(HealthWriteType.allCases.allSatisfy { controller.statuses[$0] == .unavailable })
    }

    // GIVEN write permissions changed after an initial refresh,
    // THEN operation checks and subsequent refresh observe current grants without prompting.
    @Test func refreshAndOperationCheckObserveRevocationWithoutPrompting() async {
        let client = FakeHealthKitClient(statuses: [.water: .authorized, .alcohol: .denied])
        let controller = HealthAuthorizationController(client: client)
        await controller.refreshAuthorization().value
        client.statuses[.water] = .denied
        #expect(await controller.currentAuthorization(for: .water) == .denied)
        client.statuses[.alcohol] = .authorized
        await controller.refreshAuthorization().value
        #expect(controller.statuses[.alcohol] == .authorized)
        #expect(client.requestCount == 0)
    }

    // GIVEN restricted, unavailable and unexpected authorization-request errors,
    // THEN sanitized errors preserve per-type grants and a later successful request clears the error.
    @Test func operationErrorsAreSanitizedAndDoNotOverwritePerTypeGrants() async {
        let store = AuthorizationStoreSpy()
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        let cases: [(Error, HealthAuthorizationError)] = [
            (NSError(domain: HKErrorDomain, code: HKError.Code.errorHealthDataRestricted.rawValue), .restricted),
            (NSError(domain: HKErrorDomain, code: HKError.Code.errorHealthDataUnavailable.rawValue), .unavailable),
            (NSError(domain: "synthetic", code: 1, userInfo: [NSLocalizedDescriptionKey: "private detail"]), .requestFailed)
        ]
        store.statuses[HKQuantityTypeIdentifier.dietaryWater.rawValue] = .sharingAuthorized
        for (error, expected) in cases {
            store.error = error
            await controller.requestAuthorizationFromUserAction()
            await controller.refreshAuthorization().value
            #expect(controller.requestError == expected)
            #expect(controller.statuses[.water] == .authorized)
            #expect(!controller.isRequesting)
        }
        store.error = nil
        await controller.requestAuthorizationFromUserAction()
        await controller.refreshAuthorization().value
        #expect(controller.requestError == nil)
    }

    // GIVEN an authorization request suspended in the store spy,
    // THEN another user action does not start a second request and completion clears the busy state.
    @Test func concurrentUserActionsDoNotStartOverlappingRequests() async {
        let store = AuthorizationStoreSpy()
        store.shouldSuspend = true
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        let first = Task { await controller.requestAuthorizationFromUserAction() }
        while store.continuation == nil { await Task.yield() }
        await controller.requestAuthorizationFromUserAction()
        #expect(store.requestCount == 1)
        store.continuation?.resume()
        await first.value
        #expect(!controller.isRequesting)
    }

    // GIVEN a foreground read held before returning its old grant
    // WHEN repeated refreshes and a user prompt occur on the main actor
    // THEN one read stays outstanding and only the post-prompt snapshot is published
    @Test func stalledRefreshCoalescesAndDiscardsOldGrants() async {
        let store = AuthorizationStoreSpy()
        let water = HKQuantityTypeIdentifier.dietaryWater.rawValue
        store.statuses[water] = .sharingAuthorized
        store.holdRead = true
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        let first = controller.refreshAuthorization()
        while store.readGate == nil { await Task.yield() }
        for _ in 0..<50 {
            #expect(controller.refreshAuthorization() == first)
        }
        #expect(store.statusCount == 1)
        #expect(store.requestCount == 0)
        await controller.requestAuthorizationFromUserAction()
        #expect(store.requestCount == 1)
        #expect(!controller.isRequesting)
        #expect(controller.statuses.isEmpty)
        store.statuses[water] = .sharingDenied
        store.readGate?.resume()
        await first.value
        #expect(store.statusCount == 1 + HealthWriteType.allCases.count)
        #expect(controller.statuses[.water] == .denied)
    }

    // GIVEN a cancelled permission sheet
    // WHEN the system returns cancellation and the user tries again
    // THEN grants refresh and the next explicit request is accepted
    @Test func cancelledPromptAllowsRetry() async {
        let store = AuthorizationStoreSpy()
        store.error = CancellationError()
        let controller = HealthAuthorizationController(client: AppleHealthKitClient(store: store))
        await controller.requestAuthorizationFromUserAction()
        await controller.refreshAuthorization().value
        #expect(controller.requestError == nil)
        #expect(controller.statuses[.water] == .notDetermined)
        store.error = nil
        await controller.requestAuthorizationFromUserAction()
        #expect(store.requestCount == 2)
    }

    // GIVEN a known water grant and a background refresh that never finishes during logging
    // WHEN two drinks commit and the first is deleted before that refresh returns
    // THEN neither path polls HealthKit and a later caffeine grant creates no extra jobs
    @Test(arguments: [false, true], [false, true])
    func loggingDuringPermissionRefresh(watch: Bool, enabled: Bool) async throws {
        let history = try ModelContainer(for: PersistentDrinkEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let health = try ModelContainer(for: PersistentHealthExport.self, PersistentHealthSyncPreference.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let store = AuthorizationStoreSpy()
        let client = AppleHealthKitClient(store: store)
        let session = WatchHealthSession(client: client) { health }
        let writes: SharedHistoryWrites
        if watch {
            session.setActive(true, history: history)
            session.setActive(false, history: history)
            writes = try #require(session.writes)
        } else {
            writes = SharedHistoryWrites(history: history, health: health, client: client)
        }
        let permissions = watch ? session.authorization : HealthAuthorizationController(client: client)
        try writes.worker.setEnabled(enabled)
        store.statuses[HKQuantityTypeIdentifier.dietaryWater.rawValue] = .sharingAuthorized
        await permissions.refreshAuthorization().value
        #expect(client.knownWriteGrants == [.water])
        store.holdRead = true
        let refresh = permissions.refreshAuthorization()
        while store.readGate == nil { await Task.yield() }
        defer { store.readGate?.resume() }
        let reads = store.statusCount
        let entries = (0..<2).map { _ in
            DrinkEntry(amount: .init(value: 200, unit: .milliliters), date: Date(),
                catalogueSnapshot: .init(drinkID: "test", drinkName: "Test", caffeineVariant: .regular,
                    shotCount: nil, hydrationContribution: 170, caffeineAmount: 40,
                    catalogueVersion: "1", calculationVersion: "1", catalogueSchemaVersion: 6, waterAmount: 170))
        }
        for entry in entries {
            if watch { try session.save(entry, history: history) }
            else { try writes.create(entry) }
        }
        #expect(try writes.visibleDrinks().count == 2)
        await writes.worker.pendingHandoff?.value
        _ = try writes.delete(entryIDs: [entries[0].id])
        #expect(try writes.visibleDrinks().map(\.id) == [entries[1].id])
        #expect(store.statusCount == reads && store.requestCount == 0)
        store.statuses[HKQuantityTypeIdentifier.dietaryCaffeine.rawValue] = .sharingAuthorized
        store.readGate?.resume()
        store.readGate = nil
        await refresh.value
        #expect(client.knownWriteGrants.contains(.caffeine))
        let jobs = try ModelContext(health).fetch(FetchDescriptor<PersistentHealthExport>())
        #expect(jobs.count == (enabled ? 1 : 0))
        #expect(jobs.allSatisfy { $0.entryID == entries[1].id && $0.typeID == HealthWriteType.water.rawValue })
    }

    // GIVEN denied or unavailable Health access for every type,
    // THEN local submission still saves and updates the store without requesting permissions.
    @Test(arguments: [HealthWriteAuthorization.denied, .unavailable])
    func localLoggingDoesNotNeedHealthAccess(status: HealthWriteAuthorization) async throws {
        let client = FakeHealthKitClient(statuses: Dictionary(uniqueKeysWithValues:
            HealthWriteType.allCases.map { ($0, status) }))
        let controller = HealthAuthorizationController(client: client)
        await controller.refreshAuthorization().value
        let store = WateredStore()
        let handler = DrinkSubmissionHandler(store: store, analytics: NoOpAnalyticsClient())
        let entry = DrinkEntryFixture.make(drinkID: "water", drinkName: "Water",
            hydrationRule: .ratio(1), amount: DrinkAmount(value: 250, unit: .milliliters),
            date: Date(timeIntervalSince1970: 1000))
        var saved = false
        try handler.submit(entry, method: .form, save: { _ in saved = true })
        #expect(saved)
        #expect(store.entries.count == 1)
        #expect(client.requestCount == 0)
    }
}

@MainActor
private final class AuthorizationStoreSpy: HealthAuthorizationStore {
    var isAvailable = true
    func availableForRequest() async -> Bool { isAvailable }
    var statuses: [String: HKAuthorizationStatus] = [:]
    var shared: Set<HKSampleType> = []
    var read: Set<HKObjectType> = []
    var requestCount = 0
    var statusCount = 0
    var error: Error?
    var shouldSuspend = false
    var continuation: CheckedContinuation<Void, Never>?

    var holdRead = false
    var readGate: CheckedContinuation<Void, Never>?

    func permissionStatus(for type: HealthWriteType) async -> HKAuthorizationStatus? {
        guard isAvailable else { return nil }
        let status = authorizationStatus(for: AppleHealthKitClient.quantityType(for: type))
        if holdRead {
            holdRead = false
            await withCheckedContinuation { readGate = $0 }
        }
        return status
    }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        statusCount += 1
        return statuses[type.identifier] ?? .notDetermined
    }

    func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {
        requestCount += 1
        shared = toShare
        self.read = read
        if shouldSuspend {
            await withCheckedContinuation { continuation = $0 }
        }
        if let error { throw error }
    }
}
