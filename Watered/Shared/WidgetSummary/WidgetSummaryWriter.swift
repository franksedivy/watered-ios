import Foundation
import Darwin

/// One app-owned instance serializes publications. The extension does not compile this source.
/// Call with freshly committed state in order; publication never changes the primary store.
@MainActor
final class WidgetSummaryWriter {
    enum Failure: Error, Equatable { case containerUnavailable, protectionMismatch, replacementFailed }
    private let directory: () -> URL?
    private let replace: (URL, URL) throws -> Void
    private let verifyProtection: (URL) throws -> Void

    init(directory: @escaping () -> URL?,
         replace: @escaping (URL, URL) throws -> Void = WidgetSummaryWriter.atomicReplace,
         verifyProtection: @escaping (URL) throws -> Void = WidgetSummaryWriter.verifyFileProtection) {
        self.directory = directory
        self.replace = replace
        self.verifyProtection = verifyProtection
    }

    static func production() -> WidgetSummaryWriter {
        #if DEBUG && targetEnvironment(simulator)
        // The simulator does not reliably report iOS Data Protection attributes.
        // Let file I/O errors propagate while allowing live widget development.
        return WidgetSummaryWriter(directory: WidgetSummaryContainer.productionDirectory,
                                   verifyProtection: { url in
            do {
                try verifyFileProtection(url)
            } catch Failure.protectionMismatch {
                // Physical devices and Release builds must verify the expected class.
            }
        })
        #else
        return WidgetSummaryWriter(directory: WidgetSummaryContainer.productionDirectory)
        #endif
    }

    /// Verify the staged file before replacement and the destination after replacement.
    /// If the final check throws, the caller must retry even when the new bytes are readable.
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
        try verifyProtection(directory)

        // A previous process may have terminated before rename. Only the app writer owns these files.
        for name in try manager.contentsOfDirectory(atPath: directory.path) where name.hasPrefix(".publication-") {
            try manager.removeItem(at: directory.appendingPathComponent(name))
        }
        let staged = directory.appendingPathComponent(".publication-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: staged) }
        try data.write(to: staged, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try verifyProtection(staged)
        let destination = directory.appendingPathComponent(WidgetSummaryContainer.fileName)
        try replace(staged, destination)
        try verifyProtection(destination)
    }

    nonisolated private static func atomicReplace(_ source: URL, _ destination: URL) throws {
        guard rename(source.path, destination.path) == 0 else { throw Failure.replacementFailed }
    }

    nonisolated private static func verifyFileProtection(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        try validateProtection(attributes[.protectionKey] as? FileProtectionType)
    }

    nonisolated static func validateProtection(_ protection: FileProtectionType?) throws {
        guard protection == .completeUntilFirstUserAuthentication else {
            throw Failure.protectionMismatch
        }
    }
}
