/// Reports existing refreshes without subscribing to store changes.
@MainActor
final class HistoryDiagnostics {
    enum Trigger: String {
        case significantTimeChange = "significant time change"
        case appearance, activation, query = "query change", reconciliation
        case remoteChange = "remote change", importEnded = "import ended"
    }

    /// SwiftUI can combine several revisions into one read. Keep import completion
    /// visible even if a remote-change hint arrives before that read.
    struct Revisions {
        private var latest: Trigger = .reconciliation
        private var lastImport: Int?

        mutating func record(_ trigger: Trigger, revision: Int) {
            latest = trigger
            if trigger == .importEnded { lastImport = revision }
        }

        func trigger(after previous: Int?, through current: Int?) -> Trigger {
            if let lastImport, let previous, let current,
               previous < lastImport, lastImport <= current { return .importEnded }
            return latest
        }
    }

    #if DEBUG
    /// Only the first hint after a quiet second needs a separate log line.
    struct RemoteHints {
        private var lastHint: ContinuousClock.Instant?

        mutating func shouldLog(at now: ContinuousClock.Instant = .now) -> Bool {
            defer { lastHint = now }
            guard let lastHint else { return true }
            return now - lastHint >= .seconds(1)
        }
    }
    #endif

    enum Result: String {
        case loaded, unavailable, failed = "read failed"
    }

    #if DEBUG
    private var lastHistory: (Trigger, Result)?
    private var lastPreferences: (Trigger, Result)?
    #endif

    /// Applies a single shared read only on success, preserving the display on failure.
    func refreshHistory(_ trigger: Trigger, read: () throws -> [DrinkEntry], apply: ([DrinkEntry]) -> Void) {
        do {
            apply(try read())
            history(trigger, .loaded)
        } catch {
            history(trigger, .failed)
        }
    }

    func history(_ trigger: Trigger, _ result: Result) {
        #if DEBUG
        report("history", trigger, result, previous: &lastHistory)
        #endif
    }

    func preferences(_ trigger: Trigger, _ result: Result) {
        #if DEBUG
        report("preferences", trigger, result, previous: &lastPreferences)
        #endif
    }

    #if DEBUG
    private let log: (String) -> Void

    init(log: @escaping (String) -> Void = wateredLog) {
        self.log = log
    }

    private func report(_ subject: String, _ trigger: Trigger, _ result: Result,
                        previous: inout (Trigger, Result)?) {
        if let previous, previous == (trigger, result),
           trigger != .importEnded || result != .loaded { return }
        let recovered = previous?.1 == .failed && result == .loaded
        previous = (trigger, result)
        let outcome = recovered ? "read recovered" : result.rawValue
        let retained = result == .loaded ? "" : ", current display retained"
        log("\(healthWorkerPlatform) | Today | \(trigger.rawValue) | \(subject) \(outcome)\(retained)")
    }
    #endif
}
