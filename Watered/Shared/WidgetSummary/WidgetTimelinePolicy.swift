import Foundation

/// Shared read-only timeline policy. No history, primary storage or publication dependency.
nonisolated enum WidgetTimelinePolicy {
    static let kind = "WateredSummary"

    struct Entry: Equatable {
        let date: Date
        let summary: WidgetSummaryReadResult

        /// Recheck against the rendering clock/calendar as well as provider creation time.
        ///
        /// - Parameters:
        ///   - now: Actual render time, which may be later than the entry date.
        ///   - calendar: The device’s current calendar and time zone.
        /// - Returns: A summary valid for the rendering day, or unavailable.
        func currentSummary(at now: Date, calendar: Calendar) -> WidgetSummaryReadResult {
            guard case .available(let value) = summary,
                  let current = value.forWidgetDay(at: now, calendar: calendar) else {
                return .unavailable
            }
            return .available(current)
        }
    }

    /// Always returns a current entry, even when cache data is unavailable.
    ///
    /// - Parameters:
    ///   - now: Start time of the current timeline entry.
    ///   - calendar: Defines the next local midnight, including daylight saving changes.
    ///   - read: Reads the summary once using the supplied time and calendar.
    /// - Returns: The current entry and, when day boundaries are known, an entry for the next local day.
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
    ///
    /// - Parameters:
    ///   - now: Date of the gallery entry.
    ///   - calendar: Calendar used to construct the preview day.
    ///   - hydration: Synthetic millilitres credited toward the goal. Nil represents an unknown estimate.
    ///   - unit: Display unit for the synthetic totals.
    /// - Returns: A preview entry or a placeholder if the day cannot be resolved.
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
    ///
    /// - Parameter other: Candidate summary for the same cache.
    /// - Returns: True when all fields except the generation timestamp match.
    func hasSameContent(as other: WidgetSummary) -> Bool {
        schemaVersion == other.schemaVersion && dayStart == other.dayStart && dayEnd == other.dayEnd
            && calendarIdentifier == other.calendarIdentifier && timeZoneIdentifier == other.timeZoneIdentifier
            && displayUnit == other.displayUnit && goalMillilitres == other.goalMillilitres
            && hydrationMillilitres == other.hydrationMillilitres && remainingMillilitres == other.remainingMillilitres
            && progressFraction == other.progressFraction
    }
}
