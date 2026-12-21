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
        guard case .available(let next) = entries[1].summary else {
            Issue.record("Expected a prepared empty day")
            return
        }
        #expect(next.hydrationMillilitres == 0 && next.progressFraction == 0)
        #expect(next.goalMillilitres == 2000 && next.remainingMillilitres == 2000)
        #expect(next.isValid(at: entries[1].date, calendar: calendar))
        #expect(entries[1].currentSummary(at: entries[1].date.addingTimeInterval(-1), calendar: calendar) == .unavailable)
        #expect(entries[0].currentSummary(at: entries[1].date.addingTimeInterval(-1), calendar: calendar) == sample.summary)
        #expect(entries[0].currentSummary(at: entries[1].date, calendar: calendar) == entries[1].summary)
    }

    @Test func missingChangedZoneAndFutureClockUseFallback() throws {
        let now = Date(timeIntervalSince1970: 1_795_867_200)
        let sample = WidgetTimelinePolicy.preview(at: now, calendar: calendar)
        let missing = WidgetTimelinePolicy.entries(at: now, calendar: calendar) { _, _ in .unavailable }
        #expect(missing.allSatisfy { $0.summary == .unavailable })
        var changed = calendar
        changed.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        for (date, cal) in [(now.addingTimeInterval(-1), calendar), (now, changed)] {
            let entries = WidgetTimelinePolicy.entries(at: date, calendar: cal) { _, _ in sample.summary }
            #expect(entries.allSatisfy { $0.summary == .unavailable })
        }
        #expect(WidgetTimelinePolicy.placeholder(at: now).summary == .unavailable)
        #expect(sample.summary != .unavailable)
        // Preview creation needs neither a reader nor a writer; real missing cache stays unavailable.
        #expect(WidgetTimelinePolicy.entries(at: now, calendar: calendar) { _, _ in .unavailable }[0].summary == .unavailable)
    }

    @Test(arguments: LiquidUnit.allCases)
    func rolloverKeepsSavedSettingsAndResetsEveryPriorHydrationState(unit: LiquidUnit) throws {
        let now = Date(timeIntervalSince1970: 1_795_867_200)
        let tomorrow = try #require(calendar.dateInterval(of: .day, for: now)).end
        for hydration in [nil, -250, 0, 330, 4000] as [Double?] {
            let sample = WidgetTimelinePolicy.preview(at: now, calendar: calendar, hydration: hydration, unit: unit)
            guard case .available(let original) = sample.summary else { Issue.record("Expected valid fixture"); return }
            var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
            object["goalMillilitres"] = 2700.0
            object["remainingMillilitres"] = hydration.map { max(2700 - $0, 0) } as Any? ?? NSNull()
            object["progressFraction"] = hydration.map { $0 / 2700 } as Any? ?? NSNull()
            let data = try JSONSerialization.data(withJSONObject: object)
            guard case .available(let sameDay) = WidgetSummaryCodec.decode(data, at: now, calendar: calendar,
                                                                           allowingDayRollover: true) else {
                Issue.record("Expected unchanged current-day state")
                continue
            }
            #expect(sameDay.hydrationMillilitres == hydration)
            guard case .available(let next) = WidgetSummaryCodec.decode(data, at: tomorrow, calendar: calendar,
                                                                         allowingDayRollover: true) else {
                Issue.record("Expected rollover for a validated prior day")
                continue
            }
            #expect(next.displayUnit == unit.persistenceIdentifier)
            #expect(next.goalMillilitres == 2700 && next.remainingMillilitres == 2700)
            #expect(next.hydrationMillilitres == 0 && next.progressFraction == 0)
            let presentation = WidgetPresentation(.available(next), locale: Locale(identifier: "en_GB"))
            #expect(presentation.percentage == "0%" && presentation.ringFraction == 0)
            #expect(!presentation.isUnknown)
            let later = try #require(calendar.date(byAdding: .day, value: 3, to: tomorrow))
            #expect(next.forWidgetDay(at: later, calendar: calendar)?.dayStart == calendar.startOfDay(for: later).timeIntervalSince1970)
        }
    }

    @Test func providerRefreshAfterMidnightUsesCacheSettingsUntilCurrentDataArrives() throws {
        let now = Date(timeIntervalSince1970: 1_795_867_200)
        let tomorrow = try #require(calendar.dateInterval(of: .day, for: now)).end
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(WidgetSummaryContainer.fileName)
        let reader = WidgetSummaryReader(directory: { directory })
        guard case .available(let original) = WidgetTimelinePolicy.preview(at: now, calendar: calendar).summary else { Issue.record("Expected valid fixture"); return }
        let data = try WidgetSummaryCodec.encode(original, at: now, calendar: calendar)
        try data.write(to: file)
        // App reconciliation must still see an expired cache and publish real committed data.
        #expect(reader.read(at: tomorrow, calendar: calendar) == .unavailable)
        let entries = WidgetTimelinePolicy.entries(at: tomorrow, calendar: calendar) {
            reader.read(at: $0, calendar: $1, allowingDayRollover: true)
        }
        guard case .available(let empty) = entries[0].summary else {
            Issue.record("Provider refresh lost the prepared empty day")
            return
        }
        #expect(empty.progressFraction == 0 && empty.remainingMillilitres == original.goalMillilitres)
        #expect(try Data(contentsOf: file) == data) // Extension never rewrites the cache.
        guard case .available(let logged) = WidgetTimelinePolicy.preview(at: tomorrow, calendar: calendar, hydration: 500).summary else { Issue.record("Expected valid fixture"); return }
        try WidgetSummaryCodec.encode(logged, at: tomorrow, calendar: calendar).write(to: file)
        let refreshed = WidgetTimelinePolicy.entries(at: tomorrow, calendar: calendar) {
            reader.read(at: $0, calendar: $1, allowingDayRollover: true)
        }
        #expect(refreshed[0].summary == .available(logged))
        try Data("{".utf8).write(to: file)
        #expect(reader.read(at: tomorrow, calendar: calendar, allowingDayRollover: true) == .unavailable)
        try FileManager.default.removeItem(at: file)
        #expect(reader.read(at: tomorrow, calendar: calendar, allowingDayRollover: true) == .unavailable)
    }

    @Test func rolloverNeverRescuesInvalidPayloadsOrChangedCalendars() throws {
        let now = Date(timeIntervalSince1970: 1_795_867_200)
        let tomorrow = try #require(calendar.dateInterval(of: .day, for: now)).end
        guard case .available(let original) = WidgetTimelinePolicy.preview(at: now, calendar: calendar).summary else { Issue.record("Expected valid fixture"); return }
        let data = try WidgetSummaryCodec.encode(original, at: now, calendar: calendar)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let invalidValues: [(String, Any)] = [("schemaVersion", 2), ("goalMillilitres", 0),
                                              ("progressFraction", 99), ("dayEnd", original.dayEnd + 1),
                                              ("generatedAt", original.dayEnd), ("displayUnit", "invalid")]
        for (key, badValue) in invalidValues {
            var invalid = object
            invalid[key] = badValue
            let bytes = try JSONSerialization.data(withJSONObject: invalid)
            #expect(WidgetSummaryCodec.decode(bytes, at: tomorrow, calendar: calendar, allowingDayRollover: true) == .unavailable)
        }
        var changed = calendar
        changed.timeZone = TimeZone(identifier: "Europe/London")!
        #expect(WidgetSummaryCodec.decode(data, at: tomorrow, calendar: changed, allowingDayRollover: true) == .unavailable)
        var otherCalendar = Calendar(identifier: .buddhist)
        otherCalendar.timeZone = calendar.timeZone
        #expect(WidgetSummaryCodec.decode(data, at: tomorrow, calendar: otherCalendar, allowingDayRollover: true) == .unavailable)
        #expect(WidgetSummaryCodec.decode(data, at: now.addingTimeInterval(-1), calendar: calendar, allowingDayRollover: true) == .unavailable)
        #expect(WidgetSummaryCodec.decode(Data(repeating: 32, count: WidgetSummaryCodec.maximumPayloadBytes + 1),
                                         at: tomorrow, calendar: calendar, allowingDayRollover: true) == .unavailable)
    }
}
