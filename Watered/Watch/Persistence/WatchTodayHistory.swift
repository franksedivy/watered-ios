import Foundation
import SwiftData

/// Committed Watch history, including offline saves, with the last available iPhone settings.
struct WatchTodayHistory {
    let settings: AppSettings
    let entries: [DrinkEntry]

    /// Reads the replica without seeding preferences or changing drink records.
    ///
    /// - Parameter container: Watch history replica containing settings and captured drinks.
    /// - Returns: Committed history, or nil until valid iPhone preferences arrive.
    /// - Throws: A settings or drink fetch error.
    @MainActor
    static func load(from container: ModelContainer) throws -> WatchTodayHistory? {
        let context = ModelContext(container)
        let preferences = try context.fetch(FetchDescriptor<PersistentAppSettings>())
        guard let settings = AppSettingsResolver.preferred(in: preferences)?.appSettings() else { return nil }
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        return WatchTodayHistory(settings: settings, entries: PersistentDrinkEntry.visibleEntries(in: rows))
    }

    /// Selects the same local day used for the overview.
    ///
    /// - Parameters:
    ///   - date: An instant in the day to display.
    ///   - calendar: Calendar and time zone defining the local day.
    /// - Returns: Visible drinks, newest first, with UUIDs breaking timestamp ties.
    func drinks(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> [DrinkEntry] {
        entries.filter { calendar.isDate($0.loggedAt, inSameDayAs: date) }
            .sorted {
                if $0.loggedAt != $1.loggedAt { return $0.loggedAt > $1.loggedAt }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    /// Summarizes the same local-day entries shown in Today’s Drinks.
    ///
    /// - Parameters:
    ///   - date: An instant in the day being summarised.
    ///   - calendar: Use the same calendar as the drinks list and complication.
    /// - Returns: Totals for visible entries against the saved goal.
    func snapshot(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> HydrationSnapshot {
        HydrationTracker(entries: drinks(on: date, calendar: calendar),
                         dailyGoal: settings.dailyHydrationGoal).snapshot
    }
}
