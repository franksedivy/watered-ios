#if DEBUG
import Testing
@testable import Watered

@MainActor
struct HistoryDiagnosticsTests {
    private enum Failure: Error { case synthetic }

    @Test func remoteHintBurstsResumeAfterQuietInterval() {
        var hints = HistoryDiagnostics.RemoteHints()
        let start = ContinuousClock.now
        let first = hints.shouldLog(at: start)
        let second = hints.shouldLog(at: start + .milliseconds(800))
        let third = hints.shouldLog(at: start + .milliseconds(1600))
        let next = hints.shouldLog(at: start + .milliseconds(2600))
        #expect(first && !second && !third && next)
    }

    @Test func coalescedImportRemainsVisibleOnlyForItsRefresh() {
        var revisions = HistoryDiagnostics.Revisions()
        revisions.record(.remoteChange, revision: 1)
        revisions.record(.importEnded, revision: 2)
        revisions.record(.remoteChange, revision: 3)
        #expect(revisions.trigger(after: 0, through: 3) == .importEnded)
        #expect(revisions.trigger(after: 2, through: 3) == .remoteChange)
        revisions.record(.activation, revision: 4)
        #expect(revisions.trigger(after: 3, through: 4) == .activation)
    }

    @Test func consecutiveSuccessfulImportsEachReportTheirRead() {
        var messages: [String] = []
        let diagnostics = HistoryDiagnostics { messages.append($0) }
        for _ in 0..<2 {
            diagnostics.history(.importEnded, .loaded)
            diagnostics.preferences(.importEnded, .loaded)
        }
        #expect(messages.count == 4)
    }

    @Test func importFailureRetainsDisplayAndRecoveryAppliesOnce() {
        var messages: [String] = []
        let diagnostics = HistoryDiagnostics { messages.append($0) }
        var reads = 0
        var applications = 0
        func refresh(failing: Bool) {
            diagnostics.refreshHistory(.importEnded, read: {
                reads += 1
                if failing { throw Failure.synthetic }
                return []
            }, apply: { _ in applications += 1 })
        }
        refresh(failing: false)
        diagnostics.preferences(.importEnded, .unavailable)
        refresh(failing: true)
        refresh(failing: true)
        #expect(applications == 1)
        #expect(messages.count == 3)
        #expect(messages.last?.contains("retained") == true)
        diagnostics.preferences(.importEnded, .loaded)
        refresh(failing: false)
        #expect(messages.last?.contains("recovered") == true)
        #expect(reads == 4)
        #expect(applications == 2)
    }

    @Test func preferenceFailuresAndTriggersAreIndependent() {
        var messages: [String] = []
        let diagnostics = HistoryDiagnostics { messages.append($0) }
        diagnostics.preferences(.activation, .failed)
        diagnostics.history(.query, .loaded)
        diagnostics.preferences(.remoteChange, .loaded)
        #expect(messages.last?.contains("recovered") == true)
        diagnostics.preferences(.remoteChange, .loaded)
        diagnostics.preferences(.importEnded, .loaded)
        #expect(messages.count == 4)
    }
}
#endif
