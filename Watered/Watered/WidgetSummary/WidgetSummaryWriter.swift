import Foundation
import Darwin

/// One app-owned instance serializes publications. The extension does not compile this source.
/// Call with freshly committed state in order; publication never changes the primary store.
@MainActor
final class WidgetSummaryWriter {
    enum Failure: Error, Equatable { case containerUnavailable, protectionMismatch, replacementFailed }
    private let directory: () -> URL?
    private let replace: (URL, URL) throws -> Void

    init(directory: @escaping () -> URL?,
         replace: @escaping (URL, URL) throws -> Void = WidgetSummaryWriter.atomicReplace) {
        self.directory = directory
        self.replace = replace
    }

    static func production() -> WidgetSummaryWriter {
        WidgetSummaryWriter(directory: WidgetSummaryContainer.productionDirectory)
    }

    /// Stage and verify protected bytes before atomic rename, preserving the prior cache on failure.
    func write(_ summary: WidgetSummary, at now: Date, calendar: Calendar) throws {
        let data = try WidgetSummaryCodec.encode(summary, at: now, calendar: calendar)
        guard var directory = directory() else { throw Failure.containerUnavailable }
        let manager = FileManager.default
        let protection = FileProtectionType.completeUntilFirstUserAuthentication
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.protectionKey: protection])
        try manager.setAttributes([.protectionKey: protection], ofItemAtPath: directory.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try Self.verifyProtection(directory)

        // A previous process may have terminated before rename. Only the app writer owns these files.
        for name in try manager.contentsOfDirectory(atPath: directory.path) where name.hasPrefix(".publication-") {
            try manager.removeItem(at: directory.appendingPathComponent(name))
        }
        let staged = directory.appendingPathComponent(".publication-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: staged) }
        try data.write(to: staged, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try Self.verifyProtection(staged)
        let destination = directory.appendingPathComponent(WidgetSummaryContainer.fileName)
        try replace(staged, destination)
        try Self.verifyProtection(destination)
    }

    nonisolated private static func atomicReplace(_ source: URL, _ destination: URL) throws {
        guard rename(source.path, destination.path) == 0 else { throw Failure.replacementFailed }
    }

    private static func verifyProtection(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.protectionKey] as? FileProtectionType == .completeUntilFirstUserAuthentication else {
            throw Failure.protectionMismatch
        }
    }
}
