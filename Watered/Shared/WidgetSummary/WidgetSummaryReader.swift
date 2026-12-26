import Foundation

/// Resolves only the regenerable cache, never the app's database. Tests and previews fail closed.
nonisolated enum WidgetSummaryContainer {
    static let groupIdentifier = "group.com.franksedivy.wateredapp-ios"
    static let fileName = "widget-summary-v1.json"

    static func isIsolated(environment: [String: String], arguments: [String]) -> Bool {
        environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            || environment.keys.contains(where: { $0.hasPrefix("XCTest") || $0.hasPrefix("SWIFT_TESTING") })
            || arguments.contains("-uiTestingInMemory")
            || NSClassFromString("XCTestCase") != nil
    }

    static func productionDirectory() -> URL? {
        guard !isIsolated(environment: ProcessInfo.processInfo.environment,
                          arguments: ProcessInfo.processInfo.arguments) else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)?
            .appendingPathComponent("widget-summary", isDirectory: true)
    }
}

/// Read-only bounded I/O. Opening once keeps a reader on one complete inode during replacement.
nonisolated struct WidgetSummaryReader {
    private let directory: () -> URL?

    init(directory: @escaping () -> URL?) { self.directory = directory }

    static func production() -> Self { Self(directory: WidgetSummaryContainer.productionDirectory) }

    /// Only widget timelines opt into empty-day rollover; app reconciliation reads the real cache day.
    func read(at now: Date, calendar: Calendar, allowingDayRollover: Bool = false,
              logCacheHit: Bool = true) -> WidgetSummaryReadResult {
        guard let directory = directory() else {
            wateredLog("Widget summary read skipped: shared container unavailable.")
            return .unavailable
        }
        do {
            let handle = try FileHandle(forReadingFrom: directory.appendingPathComponent(WidgetSummaryContainer.fileName))
            defer { try? handle.close() }
            // One extra byte detects oversized files without loading them into memory.
            let data = try handle.read(upToCount: WidgetSummaryCodec.maximumPayloadBytes + 1)
            let result = WidgetSummaryCodec.decode(data, at: now, calendar: calendar,
                                                   allowingDayRollover: allowingDayRollover)
            switch result {
            case .available:
                if logCacheHit { wateredLog("Widget summary read: current cache accepted.") }
            case .unavailable: wateredLog("Widget summary read: cache invalid or outside the current local day.")
            }
            return result
        } catch {
            wateredLog("Widget summary read: cache missing or unreadable.")
            return .unavailable
        }
    }
}
