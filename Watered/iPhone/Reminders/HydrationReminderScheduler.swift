import UserNotifications

@MainActor
protocol ReminderNotificationClient {
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: ReminderNotificationClient {}

/// Manages the fixed daily routine independently of goal progress and permission state.
@MainActor
struct HydrationReminderScheduler {
    private static let reminders: [(id: String, hour: Int, body: String)] = [
        ("watered.hydration.morning", 8, "Start your day with a glass of water."),
        ("watered.hydration.afternoon", 13, "A little hydration check-in. Have you had something to drink?"),
        ("watered.hydration.evening", 20, "Time to unwind. How about a herbal tea?")
    ]

    private let client: any ReminderNotificationClient

    init(client: any ReminderNotificationClient = UNUserNotificationCenter.current()) {
        self.client = client
    }

    /// Replaces pending requests by identifier. Await completion before changing the schedule again.
    /// - Throws: The first scheduling error after requesting removal of the entire routine.
    func schedule() async throws {
        do {
            for reminder in Self.reminders {
                let content = UNMutableNotificationContent()
                content.body = reminder.body
                // Leave the date and time zone unset so iOS matches local wall time each day.
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: DateComponents(hour: reminder.hour, minute: 0),
                    repeats: true
                )
                try await client.add(UNNotificationRequest(
                    identifier: reminder.id, content: content, trigger: trigger
                ))
            }
        } catch {
            cancel()
            throw error
        }
    }

    func cancel() {
        client.removePendingNotificationRequests(withIdentifiers: Self.reminders.map(\.id))
    }
}

#if DEBUG
extension HydrationReminderScheduler {
    /// One-off requests use the production copy but never replace a daily request.
    static var testRequests: [UNNotificationRequest] {
        reminders.map { reminder in
            let content = UNMutableNotificationContent()
            content.body = reminder.body
            return UNNotificationRequest(
                identifier: "debug." + reminder.id,
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
            )
        }
    }

    /// Keep every matching request so unexpected duplicates remain visible.
    static func pendingDailyRequests(in requests: [UNNotificationRequest]) -> [UNNotificationRequest] {
        reminders.flatMap { reminder in
            requests.filter { $0.identifier == reminder.id }
        }
    }
}
#endif
