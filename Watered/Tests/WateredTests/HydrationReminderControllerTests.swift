import Foundation
import Testing
import UserNotifications
@testable import Watered

@MainActor
struct HydrationReminderControllerTests {
    private let suite = UUID().uuidString
    private let client = ReminderClientSpy()
    private let analytics = ReminderAnalyticsRecorder()

    private func controller() throws -> HydrationReminderController {
        let defaults = try #require(UserDefaults(suiteName: suite))
        return HydrationReminderController(defaults: defaults, client: client)
    }

    @Test func explicitGrantRestoresMissingRequestsAndDisableSurvivesRelaunch() async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let model = try controller()
        await model.refresh()
        #expect(!model.isEnabled && model.status == .off)
        #expect(client.prompts == 0 && client.pending.isEmpty)

        await model.setEnabledFromUserAction(true, analytics: analytics)
        #expect(model.status == .active && client.pending.count == 3)
        client.pending.removeAll()
        let relaunched = try controller()
        #expect(relaunched.isEnabled && relaunched.status == .checking)
        await relaunched.refresh()
        #expect(relaunched.status == .active && client.pending.count == 3)
        await relaunched.setEnabledFromUserAction(false, analytics: analytics)
        #expect(client.pending.isEmpty && relaunched.status == .off)
        let disabled = try controller()
        await disabled.refresh()
        #expect(analytics.events == [.dailyRemindersEnabled])
        #expect(!disabled.isEnabled && client.pending.isEmpty && client.prompts == 1)
    }

    @Test func denialSettingsGrantAndRevocationPreserveIntentWithoutReprompting() async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        client.response = .denied
        let model = try controller()
        await model.setEnabledFromUserAction(true, analytics: analytics)
        #expect(model.status == .denied && client.pending.isEmpty)
        let restored = try controller()
        await restored.refresh()
        #expect(restored.isEnabled && restored.status == .denied)
        client.permission = .authorized
        await restored.refresh()
        #expect(restored.status == .active && client.pending.count == 3)
        client.permission = .denied
        await restored.refresh()
        #expect(restored.status == .denied && restored.isEnabled && client.pending.isEmpty)
        #expect(analytics.events.isEmpty)
        #expect(client.prompts == 1)
    }

    @Test func failedPermissionAndSchedulingRemainInactiveUntilRecovery() async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let model = try controller()
        client.response = nil
        await model.setEnabledFromUserAction(true, analytics: analytics)
        #expect(model.status == .permissionFailed)
        await model.refresh()
        #expect(model.status == .needsPermission && client.prompts == 1)
        client.permission = .authorized
        client.failAdd = true
        await model.setEnabledFromUserAction(true, analytics: analytics)
        #expect(analytics.events.isEmpty)
        #expect(model.isEnabled && model.status == .schedulingFailed && client.pending.isEmpty)
        client.failAdd = false
        await model.setEnabledFromUserAction(true, analytics: analytics)
        await model.refresh()
        #expect(analytics.events == [.dailyRemindersEnabled])
        #expect(model.status == .active && client.prompts == 1)
    }

    @Test func disablingDuringSchedulingClearsLateRequests() async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let model = try controller()
        let (started, signal) = AsyncStream<Void>.makeStream()
        client.onAdd = { signal.yield() }
        let enable = Task { await model.setEnabledFromUserAction(true, analytics: analytics) }
        for await _ in started { break }
        Task { client.resumeAdd?() }
        await model.setEnabledFromUserAction(false, analytics: analytics)
        await enable.value
        #expect(analytics.events.isEmpty)
        #expect(model.status == .off && client.pending.isEmpty)
    }
}

@MainActor
private final class ReminderAnalyticsRecorder: AnalyticsClient {
    var events: [AnalyticsEvent] = []
    func track(_ event: AnalyticsEvent) { events.append(event) }
}

@MainActor
private final class ReminderClientSpy: HydrationReminderClient {
    struct Failure: Error {}
    var permission = UNAuthorizationStatus.notDetermined
    var response: UNAuthorizationStatus? = .authorized
    var prompts = 0
    var failAdd = false
    var pending = Set<String>()
    var onAdd: (() -> Void)?
    var resumeAdd: (() -> Void)?

    func authorizationStatus() async -> UNAuthorizationStatus { permission }

    func requestReminderAccess() async throws {
        prompts += 1
        guard let response else { throw Failure() }
        permission = response
    }

    func add(_ request: UNNotificationRequest) async throws {
        if failAdd { throw Failure() }
        if let onAdd {
            self.onAdd = nil
            await withCheckedContinuation { continuation in
                resumeAdd = { continuation.resume() }
                onAdd()
            }
        }
        pending.insert(request.identifier)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        pending.subtract(identifiers)
    }
}
