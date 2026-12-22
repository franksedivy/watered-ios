import Foundation
import Observation
import UserNotifications

@MainActor
protocol HydrationReminderClient: ReminderNotificationClient {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestReminderAccess() async throws
}

extension UNUserNotificationCenter: HydrationReminderClient {
    func authorizationStatus() async -> UNAuthorizationStatus {
        await notificationSettings().authorizationStatus
    }

    func requestReminderAccess() async throws {
        _ = try await requestAuthorization(options: [.alert])
    }
}

/// Keeps this iPhone's opt-in separate from permission and successful scheduling.
@MainActor
@Observable
final class HydrationReminderController {
    enum Status {
        case off, checking, needsPermission, denied, active, permissionFailed, schedulingFailed
    }

    private static let preferenceKey = "hydrationRemindersEnabled"
    private let defaults: UserDefaults
    private let client: any HydrationReminderClient
    private let scheduler: HydrationReminderScheduler
    private(set) var isEnabled: Bool
    private(set) var status: Status

    init(defaults: UserDefaults = .standard, client: any HydrationReminderClient = UNUserNotificationCenter.current()) {
        self.defaults = defaults
        self.client = client
        scheduler = HydrationReminderScheduler(client: client)
        let enabled = defaults.bool(forKey: Self.preferenceKey)
        isEnabled = enabled
        status = enabled ? .checking : .off
    }

    // MARK: - User and lifecycle events

    /// Only an explicit enable may present the system permission sheet.
    func setEnabledFromUserAction(_ enabled: Bool) async {
        defaults.set(enabled, forKey: Self.preferenceKey)
        isEnabled = enabled
        await reconcile(allowPrompt: enabled)
    }

    /// Silently restore the routine or remove stale requests on launch and foreground entry.
    func refresh() async {
        await reconcile(allowPrompt: false)
    }

    // MARK: - Scheduling

    // A permission sheet can reactivate the scene while an add is still in flight.
    // Finish each scheduler operation before applying the latest intent.
    @ObservationIgnored private var currentUpdate: Task<Void, Never>?
    @ObservationIgnored private var needsUpdate = false
    @ObservationIgnored private var promptRequested = false

    private func reconcile(allowPrompt: Bool) async {
        needsUpdate = true
        promptRequested = promptRequested || allowPrompt
        status = isEnabled ? .checking : .off
        if let currentUpdate {
            await currentUpdate.value
            return
        }

        let update = Task {
            while needsUpdate {
                needsUpdate = false
                let prompt = promptRequested
                promptRequested = false
                let result = await applyPreference(allowPrompt: prompt)
                if !needsUpdate { status = result }
            }
            currentUpdate = nil
        }
        currentUpdate = update
        await update.value
    }

    private func applyPreference(allowPrompt: Bool) async -> Status {
        guard isEnabled else {
            scheduler.cancel()
            return .off
        }

        var permission = await client.authorizationStatus()
        if permission == .notDetermined && allowPrompt && isEnabled {
            do {
                try await client.requestReminderAccess()
                permission = await client.authorizationStatus()
            } catch {
                scheduler.cancel()
                return .permissionFailed
            }
        }

        guard isEnabled, permission == .authorized else {
            scheduler.cancel()
            return permission == .denied ? .denied : .needsPermission
        }
        do {
            try await scheduler.schedule()
            return .active
        } catch {
            return .schedulingFailed
        }
    }
}
