#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Watered

/// Checks the same diagnostic sequence offered on Watch without touching personal storage.
@MainActor
struct WatchStorageDiagnosticTests {
    /// Independent diagnostic instances model relaunch; failed saves preserve the first snapshot.
    @Test func saveFailureRelaunchRetryAndReset() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostic = try WatchStorageDiagnostic(root: root)
        #expect(try diagnostic.verify() == 0)
        try diagnostic.saveBaseline()
        #expect(try WatchStorageDiagnostic(root: root).verify() == 1)
        try diagnostic.simulateFailure()
        let relaunched = try WatchStorageDiagnostic(root: root)
        #expect(try relaunched.verify() == 1)
        try relaunched.retrySave()
        #expect(try WatchStorageDiagnostic(root: root).verify() == 2)
        #expect(throws: WatchStorageDiagnostic.Failure.self) { try relaunched.retrySave() }
        try relaunched.reset()
        #expect(try WatchStorageDiagnostic(root: root).verify() == 0)
    }

    /// Verification detects modified facts; the explicit diagnostic reset preserves an adjacent store.
    @Test func detectsCorruptionAndResetIsIsolated() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostic = try WatchStorageDiagnostic(root: root)
        let otherURL = root.appendingPathComponent("separate.store")
        let other = try WatchLocalStore(url: otherURL)
        let context = ModelContext(other.container)
        context.insert(PersistentAppSettings(displayUnitID: "milliliters", dailyGoalValue: 2000,
            dailyGoalUnitID: "milliliters"))
        try context.save()
        try diagnostic.saveBaseline()
        try corrupt(diagnostic.url)
        #expect(throws: WatchStorageDiagnostic.Failure.self) { try diagnostic.verify() }
        try diagnostic.reset()
        #expect(try diagnostic.verify() == 0)
        #expect(try ModelContext(other.container).fetchCount(FetchDescriptor<PersistentAppSettings>()) == 1)
    }

    /// Mutates only an isolated fixture to prove that verification compares saved facts.
    /// - Parameter url: Synthetic database location.
    /// - Throws: Opening, fetch or save errors.
    private func corrupt(_ url: URL) throws {
        let store = try WatchLocalStore(url: url)
        let context = ModelContext(store.container)
        let row = try #require(context.fetch(FetchDescriptor<PersistentDrinkEntry>()).first)
        row.catalogueDrinkName = "Changed fixture"
        try context.save()
    }
}
#endif
