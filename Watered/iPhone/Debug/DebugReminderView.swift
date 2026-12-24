#if DEBUG
import SwiftUI
import UserNotifications

/// Inspects iOS requests without changing the saved preference or requesting permission.
struct DebugReminderView: View {
    let controller: HydrationReminderController
    @State private var permission: UNAuthorizationStatus?
    @State private var pending: [UNNotificationRequest] = []
    @State private var feedback: String?
    @State private var isSending = false

    private let center = UNUserNotificationCenter.current()

    var body: some View {
        Form {
            Section {
                LabeledContent("Saved preference", value: controller.isEnabled ? "On" : "Off")
                LabeledContent("Permission", value: permissionLabel)
                LabeledContent("Time zone", value: TimeZone.current.identifier)
                Button("Refresh") { Task { await refresh() } }
            }

            Section {
                ForEach(HydrationReminderScheduler.testRequests, id: \.identifier) { request in
                    Button(label(for: request)) {
                        Task { await send(request) }
                    }
                    .disabled(permission != .authorized || isSending)
                }
                if let feedback {
                    Text(feedback).font(.footnote)
                }
            } header: {
                Text("Test in 10 seconds")
            } footer: {
                if permission == .authorized {
                    Text("Choose a reminder, then lock your iPhone or leave Watered. Tests run once, even if daily reminders are off. Choosing the same test again resets its timer.")
                } else {
                    Text("Allow notifications using Daily reminders in Profile before testing.")
                }
            }

            Section {
                if permission != nil {
                    LabeledContent("Pending", value: pending.count.formatted())
                    ForEach(pending.indices, id: \.self) { index in
                        let request = pending[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label(for: request))
                            if let trigger = request.trigger as? UNCalendarNotificationTrigger,
                               let next = trigger.nextTriggerDate() {
                                Text(next.formatted(date: .abbreviated, time: .shortened))
                                if !trigger.repeats { Text("Does not repeat") }
                            } else {
                                Text("Next trigger unavailable")
                            }
                            Text(request.identifier).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Daily reminders")
            } footer: {
                Text("Expect three when active and zero when off. Next trigger times are local. Pending requests don’t confirm delivery. Tests are excluded.")
            }
        }
        .navigationTitle("Verify reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: controller.inspectionRevision) { await refresh() }
    }

    // MARK: - Inspection

    private var permissionLabel: String {
        guard let permission else { return "Checking" }
        switch permission {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not requested"
        case .provisional: return "Provisional"
        case .ephemeral: return "Temporary"
        @unknown default: return "Unknown"
        }
    }

    private func label(for request: UNNotificationRequest) -> String {
        request.identifier.split(separator: ".").last.map { $0.capitalized } ?? request.identifier
    }

    private func refresh() async {
        let status = await center.authorizationStatus()
        let requests = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        permission = status
        pending = HydrationReminderScheduler.pendingDailyRequests(in: requests)
    }

    // MARK: - One-off tests

    private func send(_ request: UNNotificationRequest) async {
        isSending = true
        defer { isSending = false }
        let status = await center.authorizationStatus()
        permission = status
        guard status == .authorized else {
            feedback = "Test not scheduled. Check notification permission."
            return
        }
        do {
            try await center.add(request)
            feedback = "\(label(for: request)) test scheduled at \(Date.now.formatted(date: .omitted, time: .standard))."
        } catch {
            feedback = "Couldn’t schedule the test. Try again."
        }
    }
}
#endif
