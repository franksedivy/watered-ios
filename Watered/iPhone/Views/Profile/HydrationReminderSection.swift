import SwiftUI

/// Show the requested value immediately, then reflect the scheduling outcome.
struct HydrationReminderSection: View {
    let controller: HydrationReminderController
    let analytics: any AnalyticsClient

    @State private var pendingValue: Bool?

    private func setEnabled(_ enabled: Bool) {
        pendingValue = enabled
        Task {
            await controller.setEnabledFromUserAction(enabled, analytics: analytics)
            pendingValue = nil
        }
    }

    var body: some View {
        Section {
            Toggle("Daily reminders", isOn: Binding(
                get: { pendingValue ?? (controller.status == .active) },
                set: setEnabled
            ))
            .disabled(pendingValue != nil || controller.status == .checking)
            .accessibilityIdentifier("dailyRemindersToggle")

            switch controller.status {
            case .denied:
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Link("Open Notification Settings", destination: url)
                }
            case .permissionFailed, .schedulingFailed, .needsPermission:
                Button("Try again") {
                    setEnabled(true)
                }
            case .off, .checking, .active:
                EmptyView()
            }
        } header: {
            Text("Reminders")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("08:00, 13:00 and 20:00 local time.")
                switch controller.status {
                case .denied:
                    Text("Reminders are paused. Allow notifications for Watered in Settings to resume them.")
                case .needsPermission:
                    Text("Reminders are paused. Allow notifications to receive them.")
                case .permissionFailed:
                    Text("Watered couldn’t request notification permission. Reminders are paused.")
                case .schedulingFailed:
                    Text("Watered couldn’t schedule your reminders. Please try again.")
                case .off, .checking, .active:
                    EmptyView()
                }
            }
        }
    }
}
