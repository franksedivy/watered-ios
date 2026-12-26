import Foundation
import Testing
@testable import Watered

struct WatchComplicationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func matchesTodayIncludingRoundingNegativeUnknownAndOverflow() throws {
        for hydration: Double? in [0, 10, 740, 2000, 2600, -200, nil] {
            let entry = WidgetTimelinePolicy.preview(at: now, calendar: calendar, hydration: hydration)
            let value = WatchComplicationPresentation(entry.summary)
            let snapshot = HydrationSnapshot(drinkCount: 0,
                totalVolume: .init(value: 3000, unit: .milliliters),
                totalHydrationVolume: hydration.map { .init(value: $0, unit: .milliliters) },
                goalVolume: .init(value: 2000, unit: .milliliters),
                remainingHydrationVolume: hydration.map { .init(value: max(2000 - $0, 0), unit: .milliliters) },
                drinkBreakdown: [])
            let today = WatchTodayPresentation(snapshot: snapshot)
            #expect(value.ringFraction == today.liquidFraction)
            #expect(value.percentage == (hydration == nil ? "—" : today.progressText))
        }
        #expect(WatchComplicationPresentation(.unavailable).ringFraction == nil)
        #expect(WatchComplicationPresentation(.unavailable).accessibilityLabel == "Open Watered to update")
    }

    @Test func dropRoundsToNearestQuarterButRequiresGoalForFull() {
        for (hydration, fill): (Double, Double) in [(0, 0), (-200, 0), (249, 0), (250, 0.25),
                                                   (749, 0.25), (750, 0.5), (1249, 0.5),
                                                   (1250, 0.75), (1750, 0.75), (1999, 0.75),
                                                   (2000, 1), (2600, 1)] {
            let entry = WidgetTimelinePolicy.preview(at: now, calendar: calendar, hydration: hydration)
            #expect(WatchComplicationPresentation(entry.summary).dropFillFraction == fill)
        }
        #expect(WatchComplicationPresentation(.unavailable).dropFillFraction == 0)
        let unknown = WidgetTimelinePolicy.preview(at: now, calendar: calendar, hydration: nil)
        #expect(WatchComplicationPresentation(unknown.summary).dropFillFraction == 0)
    }

    @Test func midnightDoesNotCarryYesterdayProgress() throws {
        let entry = WidgetTimelinePolicy.preview(at: now, calendar: calendar, hydration: 2600)
        let nextDay = try #require(calendar.dateInterval(of: .day, for: now)).end
        let value = WatchComplicationPresentation(entry.currentSummary(at: nextDay, calendar: calendar))
        #expect(value.percentage == "0%")
        #expect(value.ringFraction == 0)
    }

    @MainActor
    @Test func publicationUsesTodayAndRetriesFailedWriteWithoutFalseReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var fail = true
        var reloads = 0
        var writes = 0
        var events: [WatchComplicationPublisher.Event] = []
        let writer = WidgetSummaryWriter(directory: {
            writes += 1
            return directory
        }, verifyProtection: { url in
            // Fail the final check after the matching bytes have already replaced the cache.
            if fail && url.lastPathComponent == WidgetSummaryContainer.fileName {
                throw WidgetSummaryWriter.Failure.protectionMismatch
            }
        })
        let reader = WidgetSummaryReader(directory: { directory })
        let publisher = WatchComplicationPublisher(reader: reader, writer: writer, log: { event in
            events.append(event)
            if event == .reloadRequested { #expect(reloads == events.filter { $0 == .reloadRequested }.count) }
        }, reload: { reloads += 1 })
        let history = WatchTodayHistory(settings: .defaults(), entries: [])
        publisher.publish(history, at: now, calendar: calendar)
        #expect(reloads == 0)
        #expect(writes == 1)
        #if DEBUG
        #expect(events == [.failed])
        #endif
        guard case .available = reader.read(at: now, calendar: calendar) else {
            Issue.record("Expected readable bytes after the final check failed")
            return
        }
        fail = false
        publisher.publish(history, at: now, calendar: calendar)
        #expect(reloads == 1)
        let saved = try #require({ if case .available(let value) = reader.read(at: now, calendar: calendar) { value } else { nil } }())
        #expect(saved.progressFraction == history.snapshot(at: now, calendar: calendar).hydrationProgress)
        publisher.publish(history, at: now, calendar: calendar)
        publisher.publish(history, at: now, calendar: calendar)
        #expect(writes == 2)
        #expect(reloads == 1)
        #if DEBUG
        #expect(events == [.failed, .retry, .recovered, .reloadRequested, .unchanged])
        #endif

        let nextDay = try #require(calendar.dateInterval(of: .day, for: now)).end
        publisher.publish(history, at: nextDay, calendar: calendar)
        #expect(writes == 3)
        #expect(reloads == 2)
        #if DEBUG
        #expect(events.suffix(2) == [.written, .reloadRequested])
        #endif
    }
}
