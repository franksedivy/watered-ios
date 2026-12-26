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

// MARK: - Today Refresh

/// A failed read retains the last display. Missing settings return Today to waiting.
@MainActor
struct WatchTodayRefresh {
    enum Trigger: String {
        case activation, dayChange = "day change", localSave = "local save", `import`
        case complication = "complication link"
    }

    enum Status: String {
        case waiting = "waiting for settings"
        case loaded
        case retained = "read failed, previous history retained"
        case unavailable = "read failed, no history available"
    }

    private(set) var history: WatchTodayHistory?
    private(set) var status: Status?
    var failedToRead: Bool { status == .retained || status == .unavailable }

    #if DEBUG
    private var lastTrigger: Trigger?
    #endif

    /// Reads once and offers every loaded snapshot to the complication publisher.
    /// - Parameters:
    ///   - trigger: Source of the existing refresh request.
    ///   - load: Synchronous history read returning nil while settings are missing.
    ///   - publish: Called once for loaded history, including history with no drinks.
    ///   - log: Receives Debug transitions only.
    mutating func reload(_ trigger: Trigger, load: () throws -> WatchTodayHistory?,
                         publish: (WatchTodayHistory) -> Void, log: (String) -> Void = wateredLog) {
        #if DEBUG
        let previous = status
        let wasFailing = failedToRead
        #endif
        do {
            history = try load()
            status = history == nil ? .waiting : .loaded
        } catch {
            status = history == nil ? .unavailable : .retained
        }
        #if DEBUG
        if let status, status != previous || trigger != lastTrigger {
            let recovery = wasFailing && !failedToRead ? "read recovered, " : ""
            log("Watch | Today | \(trigger.rawValue) | \(recovery)\(status.rawValue)")
            lastTrigger = trigger
        }
        #endif
        if !failedToRead, let history { publish(history) }
    }
}
