import Foundation
import WidgetKit

/// Publishes only the history successfully read for Today. Cache failure never affects logging.
@MainActor
final class WatchComplicationPublisher {
    enum Event: String {
        case dayUnavailable = "publication skipped, day unavailable"
        case unchanged = "publication skipped, summary unchanged"
        case retry = "retrying cache write"
        case failed = "cache write failed, retry pending"
        case written = "cache written"
        case recovered = "cache written after retry"
        case reloadRequested = "timeline reload requested"
    }

    private let reader: WidgetSummaryReader
    private let writer: WidgetSummaryWriter
    private let reload: () -> Void
    private var needsRetry = false

    #if DEBUG
    private let log: (Event) -> Void
    private var lastEvent: Event?
    #endif

    /// Connects publication to the Watch cache and WidgetKit.
    ///
    /// - Parameters:
    ///   - reader: Reads the last summary to avoid redundant writes.
    ///   - writer: Replaces the cache. Nil selects the production writer.
    ///   - log: Receives Debug publication events without cache contents.
    ///   - reload: Requests a complication timeline refresh after a successful write.
    init(reader: WidgetSummaryReader = .production(), writer: WidgetSummaryWriter? = nil,
         log: @escaping (Event) -> Void = { wateredLog("Watch | Complication | \($0.rawValue)") },
         reload: @escaping () -> Void = {
             WidgetCenter.shared.reloadTimelines(ofKind: WatchComplicationPresentation.kind)
         }) {
        self.reader = reader
        self.writer = writer ?? .production()
        self.reload = reload
        #if DEBUG
        self.log = log
        #endif
    }

    /// Retry even matching bytes after a failed write because final protection checks can fail after replacement.
    /// Request a timeline reload only after the writer confirms success.
    ///
    /// - Parameters:
    ///   - history: The committed history used for the Today screen.
    ///   - now: Timestamp used to select the day and date the cache.
    ///   - calendar: Local calendar used for both totals and day boundaries.
    func publish(_ history: WatchTodayHistory, at now: Date = .now, calendar: Calendar = .current) {
        guard let day = calendar.dateInterval(of: .day, for: now) else {
            report(.dayUnavailable)
            return
        }
        let summary = WidgetSummary(snapshot: history.snapshot(at: now, calendar: calendar),
            displayUnit: history.settings.displayUnit, generatedAt: now, day: day, calendar: calendar)
        if !needsRetry, case .available(let previous) = reader.read(at: now, calendar: calendar, logCacheHit: false),
           previous.hasSameContent(as: summary) {
            report(.unchanged)
            return
        }
        let retrying = needsRetry
        if retrying { report(.retry) }
        needsRetry = true
        do {
            try writer.write(summary, at: now, calendar: calendar)
            needsRetry = false
            report(retrying ? .recovered : .written)
            reload()
            report(.reloadRequested)
        } catch {
            report(.failed)
        }
    }

    private func report(_ event: Event) {
        #if DEBUG
        if event == lastEvent && (event == .unchanged || event == .dayUnavailable) { return }
        lastEvent = event
        log(event)
        #endif
    }
}
