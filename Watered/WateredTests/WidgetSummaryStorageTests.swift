import Foundation
import Testing
@testable import Watered

@MainActor
struct WidgetSummaryStorageTests {
    private let now = Date(timeIntervalSince1970: 1_795_867_200)
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return value
    }

    private func summary(goal: Double = 2000) throws -> WidgetSummary {
        let settings = AppSettings(displayUnit: .milliliters,
                                   dailyHydrationGoal: HydrationGoal(amount: DrinkAmount(value: goal, unit: .milliliters)))
        let result = WidgetSummaryDerivation.derive(committedEntries: [], appliedSettings: settings,
                                                    at: now, calendar: calendar)
        guard case .available(let summary) = result else { throw WidgetSummaryCodec.EncodingFailure.invalidSummary }
        return summary
    }

    private func withDirectory(_ operation: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try operation(directory)
    }

    @Test func roundTripReplacementAndProtection() throws {
        try withDirectory { directory in
            let writer = WidgetSummaryWriter(directory: { directory })
            let reader = WidgetSummaryReader(directory: { directory })
            let first = try summary()
            try writer.write(first, at: now, calendar: calendar)
            #expect(reader.read(at: now, calendar: calendar) == .available(first))
            let openReader = try FileHandle(forReadingFrom: directory.appendingPathComponent(WidgetSummaryContainer.fileName))
            defer { try? openReader.close() }
            let second = try summary(goal: 2500)
            try writer.write(second, at: now, calendar: calendar)
            #expect(reader.read(at: now, calendar: calendar) == .available(second))
            #expect(WidgetSummaryCodec.decode(try openReader.readToEnd(), at: now, calendar: calendar) == .available(first))
            #expect(throws: (any Error).self) {
                try writer.write(second, at: now.addingTimeInterval(-1), calendar: calendar)
            }
            #expect(reader.read(at: now, calendar: calendar) == .available(second))
            for url in [directory, directory.appendingPathComponent(WidgetSummaryContainer.fileName)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                #expect(attributes[.protectionKey] as? FileProtectionType == .completeUntilFirstUserAuthentication)
            }
            #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [WidgetSummaryContainer.fileName])
        }
    }

    @Test func failedReplacementPreservesOldPayloadAndCleansStaging() throws {
        try withDirectory { directory in
            let first = try summary()
            try WidgetSummaryWriter(directory: { directory }).write(first, at: now, calendar: calendar)
            let reader = WidgetSummaryReader(directory: { directory })
            let failing = WidgetSummaryWriter(directory: { directory }, replace: { staged, _ in
                #expect(FileManager.default.fileExists(atPath: staged.path))
                #expect(reader.read(at: now, calendar: calendar) == .available(first))
                throw CocoaError(.fileWriteOutOfSpace)
            })
            #expect(throws: (any Error).self) { try failing.write(try summary(goal: 3000), at: now, calendar: calendar) }
            #expect(reader.read(at: now, calendar: calendar) == .available(first))
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [WidgetSummaryContainer.fileName])
        }
    }

    @Test func missingCorruptOversizedUnsupportedAndInterruptedCachesRecover() throws {
        try withDirectory { directory in
            let reader = WidgetSummaryReader(directory: { directory })
            #expect(reader.read(at: now, calendar: calendar) == .unavailable)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(WidgetSummaryContainer.fileName)
            let value = try summary()
            var unsupported = try #require(JSONSerialization.jsonObject(with: WidgetSummaryCodec.encode(value, at: now, calendar: calendar)) as? [String: Any])
            unsupported["schemaVersion"] = 2
            for bytes in [Data("{".utf8), Data(repeating: 32, count: WidgetSummaryCodec.maximumPayloadBytes + 1),
                          try JSONSerialization.data(withJSONObject: unsupported)] {
                try bytes.write(to: file)
                #expect(reader.read(at: now, calendar: calendar) == .unavailable)
                try WidgetSummaryWriter(directory: { directory }).write(value, at: now, calendar: calendar)
                #expect(reader.read(at: now, calendar: calendar) == .available(value))
            }
            // A terminated writer's private staging file is never a published summary.
            try Data("partial".utf8).write(to: directory.appendingPathComponent(".publication-interrupted"))
            #expect(reader.read(at: now, calendar: calendar) == .available(value))
            try WidgetSummaryWriter(directory: { directory }).write(value, at: now, calendar: calendar)
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [WidgetSummaryContainer.fileName])
            #expect(reader.read(at: now.addingTimeInterval(86400), calendar: calendar) == .unavailable)
        }
    }

    @Test func unavailableContainerAndInaccessiblePathFailSafely() throws {
        #expect(WidgetSummaryReader(directory: { nil }).read(at: now, calendar: calendar) == .unavailable)
        #expect(throws: WidgetSummaryWriter.Failure.containerUnavailable) {
            try WidgetSummaryWriter(directory: { nil }).write(try summary(), at: now, calendar: calendar)
        }
        try withDirectory { directory in
            // A regular file cannot be traversed as a cache directory; real I/O fails.
            try Data().write(to: directory)
            #expect(WidgetSummaryReader(directory: { directory }).read(at: now, calendar: calendar) == .unavailable)
            #expect(throws: (any Error).self) {
                try WidgetSummaryWriter(directory: { directory }).write(try summary(), at: now, calendar: calendar)
            }
            #expect(try Data(contentsOf: directory).isEmpty)
        }
    }

    @Test func productionAccessIsDisabledInTestsAndPreviewLaunches() {
        #expect(WidgetSummaryContainer.productionDirectory() == nil)
        #expect(WidgetSummaryReader.production().read(at: now, calendar: calendar) == .unavailable)
        for environment in [["XCODE_RUNNING_FOR_PREVIEWS": "1"], ["XCTestConfigurationFilePath": "fixture"],
                            ["XCTestBundlePath": "fixture"], ["SWIFT_TESTING_ENABLED": "1"]] {
            #expect(WidgetSummaryContainer.isIsolated(environment: environment, arguments: []))
        }
        #expect(WidgetSummaryContainer.isIsolated(environment: [:], arguments: ["-uiTestingInMemory"]))
        #expect(throws: WidgetSummaryWriter.Failure.containerUnavailable) {
            try WidgetSummaryWriter.production().write(try summary(), at: now, calendar: calendar)
        }
    }
}
