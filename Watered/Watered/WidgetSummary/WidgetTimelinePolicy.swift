import Foundation

/// Shared read-only timeline policy. No history, primary storage or publication dependency.
nonisolated enum WidgetTimelinePolicy {
    static let kind = "WateredSummary"

    struct Entry: Equatable {
        let date: Date
        let summary: WidgetSummaryReadResult

        /// Recheck against the rendering clock/calendar as well as provider creation time.
        func currentSummary(at now: Date, calendar: Calendar) -> WidgetSummaryReadResult {
            guard case .available(let value) = summary,
                  let current = value.forWidgetDay(at: now, calendar: calendar) else {
                return .unavailable
            }
            return .available(current)
        }
    }

    /// Always returns a current entry, even when cache data is unavailable.
    static func entries(at now: Date, calendar: Calendar,
                        read: (Date, Calendar) -> WidgetSummaryReadResult) -> [Entry] {
        let value = read(now, calendar)
        let first = Entry(date: now, summary: value)
        let current = Entry(date: now, summary: first.currentSummary(at: now, calendar: calendar))
        guard let day = calendar.dateInterval(of: .day, for: now) else { return [current] }
        // Prepare the next empty day without writing the cache or opening the primary store.
        return [current, Entry(date: day.end, summary: current.currentSummary(at: day.end, calendar: calendar))]
    }

    static func placeholder(at now: Date) -> Entry { Entry(date: now, summary: .unavailable) }

    /// Gallery-only synthetic values; this path cannot read or write the user's cache.
    static func preview(at now: Date, calendar: Calendar, hydration: Double? = 1000,
                        unit: LiquidUnit = .milliliters) -> Entry {
        guard let day = calendar.dateInterval(of: .day, for: now) else { return placeholder(at: now) }
        let summary = WidgetSummary(previewAt: now, day: day, calendar: calendar, hydration: hydration, unit: unit)
        return Entry(date: now, summary: .available(summary))
    }
}

nonisolated extension WidgetSummary {
    fileprivate init(previewAt now: Date, day: DateInterval, calendar: Calendar, hydration: Double?, unit: LiquidUnit) {
        schemaVersion = 1
        generatedAt = now.timeIntervalSince1970
        dayStart = day.start.timeIntervalSince1970
        dayEnd = day.end.timeIntervalSince1970
        calendarIdentifier = String(describing: calendar.identifier)
        timeZoneIdentifier = calendar.timeZone.identifier
        displayUnit = unit.persistenceIdentifier
        goalMillilitres = 2000
        hydrationMillilitres = hydration
        remainingMillilitres = hydration.map { max(2000 - $0, 0) }
        progressFraction = hydration.map { $0 / 2000 }
    }

    /// Generation time is deliberately excluded: unchanged valid data has no age expiry.
    func hasSameContent(as other: WidgetSummary) -> Bool {
        schemaVersion == other.schemaVersion && dayStart == other.dayStart && dayEnd == other.dayEnd
            && calendarIdentifier == other.calendarIdentifier && timeZoneIdentifier == other.timeZoneIdentifier
            && displayUnit == other.displayUnit && goalMillilitres == other.goalMillilitres
            && hydrationMillilitres == other.hydrationMillilitres && remainingMillilitres == other.remainingMillilitres
            && progressFraction == other.progressFraction
    }
}
