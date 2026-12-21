import Foundation
import SwiftData

/// Committed Watch history, including offline saves, with the last available iPhone settings.
struct WatchTodayHistory {
    let settings: AppSettings
    let entries: [DrinkEntry]

    /// Reads the replica without seeding preferences or changing drink records.
    /// Returns nil until valid iPhone preferences are available. Fetch failures propagate.
    @MainActor
    static func load(from container: ModelContainer) throws -> WatchTodayHistory? {
        let context = ModelContext(container)
        let preferences = try context.fetch(FetchDescriptor<PersistentAppSettings>())
        guard let settings = AppSettingsResolver.preferred(in: preferences)?.appSettings() else { return nil }
        let rows = try context.fetch(FetchDescriptor<PersistentDrinkEntry>())
        return WatchTodayHistory(settings: settings, entries: PersistentDrinkEntry.visibleEntries(in: rows))
    }

    /// Returns visible drinks for the supplied local day, newest first.
    func drinks(on date: Date, calendar: Calendar = .autoupdatingCurrent) -> [DrinkEntry] {
        entries.filter { calendar.isDate($0.loggedAt, inSameDayAs: date) }
            .sorted {
                if $0.loggedAt != $1.loggedAt { return $0.loggedAt > $1.loggedAt }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    /// Summarizes the same local-day entries shown in Today’s Drinks.
    func snapshot(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> HydrationSnapshot {
        HydrationTracker(entries: drinks(on: date, calendar: calendar),
                         dailyGoal: settings.dailyHydrationGoal).snapshot
    }
}
