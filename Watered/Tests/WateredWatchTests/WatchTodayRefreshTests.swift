#if DEBUG
import Testing
@testable import Watered

@MainActor
struct WatchTodayRefreshTests {
    private enum Failure: Error { case synthetic }

    @Test func refreshTransitionsPreserveReadAndPublicationCounts() {
        var today = WatchTodayRefresh()
        let snapshot = WatchTodayHistory(settings: .defaults(), entries: [])
        var reads = 0
        var publications = 0
        var messages: [String] = []

        func refresh(_ trigger: WatchTodayRefresh.Trigger, _ result: Result<WatchTodayHistory?, Failure>) {
            today.reload(trigger, load: {
                reads += 1
                return try result.get()
            }, publish: { _ in publications += 1 }, log: { messages.append($0) })
        }

        refresh(.activation, .success(nil))
        refresh(.activation, .success(nil))
        #expect(today.status == .waiting)
        #expect(messages.count == 1)
        refresh(.import, .success(snapshot))
        #expect(today.status == .loaded)
        refresh(.dayChange, .failure(.synthetic))
        #expect(today.status == .retained)
        #expect(today.history != nil)
        #expect(publications == 1)
        refresh(.localSave, .success(snapshot))
        #expect(today.status == .loaded)
        #expect(messages.last?.contains("recovered") == true)
        refresh(.localSave, .success(snapshot))
        #expect(messages.count == 4)
        #expect(reads == 6)
        #expect(publications == 3)
    }

    @Test func missingSettingsClearHistoryAndFailureCannotRestoreIt() {
        var today = WatchTodayRefresh()
        let snapshot = WatchTodayHistory(settings: .defaults(), entries: [])
        today.reload(.activation, load: { snapshot }, publish: { _ in })
        today.reload(.import, load: { nil }, publish: { _ in Issue.record("Published missing history") })
        today.reload(.import, load: { throw Failure.synthetic }, publish: { _ in Issue.record("Published stale history") })
        #expect(today.status == .unavailable)
        #expect(today.history == nil)
        #expect(today.failedToRead)
    }
}
#endif
