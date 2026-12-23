import Foundation
import Testing
import UserNotifications
@testable import Watered

@MainActor
struct HydrationReminderSchedulerTests {
    @Test func dailyTriggersFollowLocalTimeAcrossClockAndZoneChanges() async throws {
        let client = NotificationClient()
        try await HydrationReminderScheduler(client: client).schedule()
        let expected = [
            8: "Start your day with a glass of water.",
            13: "A little hydration check-in. Have you had something to drink?",
            20: "Time to unwind. How about a herbal tea?"
        ]
        for (hour, body) in expected {
            let request = try #require(client.pending.values.first { $0.content.body == body })
            let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)
            #expect(trigger.repeats)
            #expect(trigger.dateComponents == DateComponents(hour: hour, minute: 0))

            // Match the same trigger on both sides of each UK clock change and after travel.
            for (zone, month, day, offset) in [
                ("Europe/London", 3, 28, 0), ("Europe/London", 3, 29, 1),
                ("Europe/London", 10, 24, 1), ("Europe/London", 10, 25, 0),
                ("America/New_York", 10, 25, -4)
            ] {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: zone))
                let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
                let next = calendar.nextDate(after: midnight, matching: trigger.dateComponents, matchingPolicy: .strict)
                var utc = Calendar(identifier: .gregorian)
                utc.timeZone = .gmt
                let start = try #require(utc.date(from: DateComponents(year: 2026, month: month, day: day)))
                #expect(next == start.addingTimeInterval(TimeInterval((hour - offset) * 3600)))
            }
        }
    }

    @Test func reschedulingReplacesTheRoutineAndCancellationPreservesOtherRequests() async throws {
        let client = NotificationClient()
        let scheduler = HydrationReminderScheduler(client: client)
        try await scheduler.schedule()
        try await scheduler.schedule()
        #expect(client.pending.count == 4)
        scheduler.cancel()
        #expect(Array(client.pending.keys) == ["other"])
    }

    #if DEBUG
    @Test func testNotificationsMatchDailyCopyWithoutReplacingOrCountingAsDailyRequests() async throws {
        let client = NotificationClient()
        let scheduler = HydrationReminderScheduler(client: client)
        try await scheduler.schedule()
        let tests = HydrationReminderScheduler.testRequests
        for request in tests {
            let trigger = try #require(request.trigger as? UNTimeIntervalNotificationTrigger)
            #expect(trigger.timeInterval == 10 && !trigger.repeats)
            try await client.add(request)
        }
        let daily = HydrationReminderScheduler.pendingDailyRequests(in: Array(client.pending.values))
        #expect(daily.count == 3 && client.pending.count == 7)
        #expect(daily.map { $0.content.body } == tests.map { $0.content.body })
        scheduler.cancel()
        #expect(HydrationReminderScheduler.pendingDailyRequests(in: Array(client.pending.values)).isEmpty)
        #expect(tests.allSatisfy { client.pending[$0.identifier] != nil })
    }
    #endif

    @Test func failedReplacementClearsBothNewAndPreviouslyScheduledReminders() async throws {
        let client = NotificationClient()
        let scheduler = HydrationReminderScheduler(client: client)
        try await scheduler.schedule()
        client.failOnAttempt = 5
        await #expect(throws: NotificationClient.Failure.self) {
            try await scheduler.schedule()
        }
        #expect(Array(client.pending.keys) == ["other"])
    }
}

@MainActor
private final class NotificationClient: ReminderNotificationClient {
    struct Failure: Error {}

    var pending = ["other": UNNotificationRequest(
        identifier: "other", content: UNMutableNotificationContent(), trigger: nil
    )]
    var failOnAttempt: Int?
    private var attempts = 0

    func add(_ request: UNNotificationRequest) async throws {
        attempts += 1
        if attempts == failOnAttempt { throw Failure() }
        pending[request.identifier] = request
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        for identifier in identifiers {
            pending.removeValue(forKey: identifier)
        }
    }
}
