import Foundation
import Testing
@testable import Watered

struct WidgetTimelineTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return value
    }

    @Test(arguments: [(2026, 3, 29, 23), (2026, 10, 25, 25), (2026, 11, 29, 24)])
    func appClosedRolloverUsesCalendarDay(year: Int, month: Int, day: Int, hours: Int) throws {
        let now = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
        let sample = WidgetTimelinePolicy.preview(at: now, calendar: calendar)
        var reads = 0
        let entries = WidgetTimelinePolicy.entries(at: now, calendar: calendar) { _, _ in
            reads += 1
            return sample.summary
        }
        #expect(reads == 1 && entries.count == 2)
        #expect(entries[0].summary == sample.summary)
        #expect(entries[1].date.timeIntervalSince(now) == Double(hours * 3600))
        #expect(entries[1].summary == .unavailable)
        #expect(entries[0].currentSummary(at: entries[1].date.addingTimeInterval(-1), calendar: calendar) == sample.summary)
        #expect(entries[0].currentSummary(at: entries[1].date, calendar: calendar) == .unavailable)
    }

    @Test func missingWrongDayZoneAndFutureClockUseFallback() throws {
        let now = Date(timeIntervalSince1970: 1_795_867_200)
        let sample = WidgetTimelinePolicy.preview(at: now, calendar: calendar)
        let missing = WidgetTimelinePolicy.entries(at: now, calendar: calendar) { _, _ in .unavailable }
        #expect(missing.allSatisfy { $0.summary == .unavailable })
        var changed = calendar
        changed.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for (date, cal) in [(now.addingTimeInterval(-1), calendar), (now.addingTimeInterval(86400), calendar), (now, changed)] {
            let entries = WidgetTimelinePolicy.entries(at: date, calendar: cal) { _, _ in sample.summary }
            #expect(entries.allSatisfy { $0.summary == .unavailable })
        }
        #expect(WidgetTimelinePolicy.placeholder(at: now).summary == .unavailable)
        #expect(sample.summary != .unavailable)
        // Preview creation needs neither a reader nor a writer; real missing cache stays unavailable.
        #expect(WidgetTimelinePolicy.entries(at: now, calendar: calendar) { _, _ in .unavailable }[0].summary == .unavailable)
    }
}
