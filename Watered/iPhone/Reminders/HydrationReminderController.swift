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
    /// - Parameters:
    ///   - enabled: The requested preference, including an explicit retry when paused.
    ///   - analytics: Receives a single event if this action activates the routine.
    func setEnabledFromUserAction(_ enabled: Bool, analytics: any AnalyticsClient) async {
        pendingEnableAnalytics = enabled && status != .active ? analytics : nil
        wateredLog(enabled ? "Reminders: enable requested" : "Reminders: disabled, cancellation requested")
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
    @ObservationIgnored private var pendingEnableAnalytics: (any AnalyticsClient)?
    @ObservationIgnored private var currentUpdate: Task<Void, Never>?
    @ObservationIgnored private var needsUpdate = false
    @ObservationIgnored private var promptRequested = false

    private func reconcile(allowPrompt: Bool) async {
        needsUpdate = true
        promptRequested = promptRequested || allowPrompt
        // Preserve the last visible outcome during silent foreground checks.
        if allowPrompt { status = .checking }
        if !isEnabled { status = .off }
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
                if !needsUpdate {
                    status = result
                    #if DEBUG
                    logOutcome(result)
                    inspectionRevision += 1
                    #endif
                    if result == .active { pendingEnableAnalytics?.track(.dailyRemindersEnabled) }
                    pendingEnableAnalytics = nil
                }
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

    #if DEBUG
    // MARK: - Diagnostics

    /// Refresh the inspector after foreground reconciliation finishes scheduling.
    private(set) var inspectionRevision = 0

    // Suppress repeated outcomes from silent foreground refreshes.
    @ObservationIgnored private var lastOutcome: Status = .off

    private func logOutcome(_ result: Status) {
        guard pendingEnableAnalytics != nil || result != lastOutcome else { return }
        defer { lastOutcome = result }
        let hadPermission = lastOutcome == .active || lastOutcome == .schedulingFailed
        switch result {
        case .active, .schedulingFailed:
            if !hadPermission { wateredLog("Reminders: notification permission granted") }
            wateredLog(result == .active ? "Reminders: 3 daily reminders scheduled" : "Reminders: scheduling failed")
        case .denied:
            wateredLog(hadPermission ? "Reminders: permission revoked" : "Reminders: notification permission denied")
        case .permissionFailed:
            wateredLog("Reminders: permission request failed")
        case .needsPermission:
            wateredLog("Reminders: notification permission required")
        case .off, .checking:
            break
        }
    }
    #endif
}
