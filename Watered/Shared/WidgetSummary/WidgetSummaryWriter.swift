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

    /// Configures the cache location and the operations used to publish a protected file.
    ///
    /// - Parameters:
    ///   - directory: Resolves the shared directory, returning nil when unavailable.
    ///   - replace: Atomically moves the staged file over the destination, in that argument order.
    ///   - verifyProtection: Checks the directory, staged file and final destination individually.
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
    ///
    /// - Parameters:
    ///   - summary: Committed totals and preferences for the publication day.
    ///   - now: Timestamp used to validate the payload before writing.
    ///   - calendar: Calendar defining the local day being published.
    /// - Throws: A validation, container, file operation or protection error.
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

    /// Replaces the destination in one filesystem operation.
    ///
    /// - Parameters:
    ///   - source: Staged file on the same volume as the destination.
    ///   - destination: Published cache path observed by readers.
    /// - Throws: A replacement failure if the rename fails.
    nonisolated private static func atomicReplace(_ source: URL, _ destination: URL) throws {
        guard rename(source.path, destination.path) == 0 else { throw Failure.replacementFailed }
    }

    nonisolated private static func verifyFileProtection(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        try validateProtection(attributes[.protectionKey] as? FileProtectionType)
    }

    /// Requires the cache to remain protected until the first device unlock.
    ///
    /// - Parameter protection: Protection attribute read from the file or directory. Missing attributes fail validation.
    /// - Throws: A protection mismatch for any other class or a missing value.
    nonisolated static func validateProtection(_ protection: FileProtectionType?) throws {
        guard protection == .completeUntilFirstUserAuthentication else {
            throw Failure.protectionMismatch
        }
    }
}
