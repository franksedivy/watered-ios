import Foundation
import Testing
@testable import Watered

@MainActor
struct WidgetNavigationTests {
    private var draft: AddDrinkSheetDraft {
        AddDrinkSheetDraft(categoryID: "coffee", drinkID: "latte", caffeineVariant: .decaf,
                           shotCount: 3, volumeValue: 500, unit: .milliliters)
    }

    @Test(arguments: WidgetRoute.allCases)
    func coldNavigation(_ route: WidgetRoute) {
        var state = WateredNavigationState()
        let handled = state.handle(route.url)
        #expect(handled)
        #expect(state.selectedTab == .today)
        #expect(state.isShowingAddDrinkSheet == (route == .addDrink))
        #expect(state.draftMethod == (route == .addDrink ? .widget : nil))
        #expect(state.addDrinkDraft == nil)
    }

    @Test(arguments: [AddDrinkSubmissionMethod.form, .widget])
    func warmLinksPreserveOpenAndDismissedDrafts(_ original: AddDrinkSubmissionMethod) {
        var state = WateredNavigationState()
        state.selectedTab = .stats
        state.openAddDrink(method: original)
        state.addDrinkDraft = draft
        let handled = state.handle(WidgetRoute.today.url)
        #expect(handled)
        #expect(state.selectedTab == .today)
        #expect(state.isShowingAddDrinkSheet)
        #expect(state.addDrinkDraft == draft)
        #expect(state.draftMethod == original)
        state.isShowingAddDrinkSheet = false
        state.handle(WidgetRoute.today.url)
        #expect(!state.isShowingAddDrinkSheet)
        state.handle(WidgetRoute.addDrink.url)
        #expect(state.isShowingAddDrinkSheet)
        #expect(state.addDrinkDraft == draft)
        #expect(state.submissionMethod(for: .form) == original)
        #expect(state.submissionMethod(for: .recent) == .recent)
    }

    @Test func untouchedOpenFormRetainsOriginalAttribution() {
        var state = WateredNavigationState()
        state.openAddDrink()
        state.handle(WidgetRoute.addDrink.url)
        #expect(state.submissionMethod(for: .form) == .form)
        state.isShowingAddDrinkSheet = false
        state.openAddDrink(method: .widget)
        #expect(state.submissionMethod(for: .form) == .form)
    }

    @Test func profileDismissalSerializesPresentationAndLatestRouteWins() {
        var state = WateredNavigationState()
        state.isShowingProfileSheet = true
        state.handle(WidgetRoute.addDrink.url)
        #expect(!state.isShowingProfileSheet)
        #expect(!state.isShowingAddDrinkSheet)
        state.handle(WidgetRoute.today.url)
        state.profileDismissed()
        #expect(!state.isShowingAddDrinkSheet)
        state.isShowingProfileSheet = true
        state.handle(WidgetRoute.addDrink.url)
        state.profileDismissed()
        #expect(state.isShowingAddDrinkSheet)
        #expect(state.draftMethod == .widget)
    }

    @Test(arguments: ["https://widget/today", "watered://other/today", "watered://widget/log",
                      "watered://widget/today?drink=water", "watered://widget/add-drink#x",
                      "watered://user@widget/today", "watered://widget:80/today", "watered:///today",
                      "watered://widget/today/", "watered://widget/%74oday", "watered://widget/../today"])
    func invalidURLsHaveNoEffects(_ text: String) throws {
        var state = WateredNavigationState()
        state.selectedTab = .stats
        state.openAddDrink()
        state.addDrinkDraft = draft
        let handled = state.handle(try #require(URL(string: text)))
        #expect(!handled)
        #expect(state.selectedTab == .stats)
        #expect(state.isShowingAddDrinkSheet)
        #expect(state.addDrinkDraft == draft)
        #expect(state.draftMethod == .form)
    }

    #if DEBUG
    // MARK: - Route Diagnostics

    @Test(arguments: WidgetRoute.allCases)
    func immediateAndDeferredHandlingAreDistinct(_ route: WidgetRoute) {
        var state = WateredNavigationState()
        var messages: [String] = []
        state.logRoute = { messages.append($0) }
        state.handle(route.url)
        #expect(messages.count == 1)
        state.didSave(method: .form)
        state.isShowingProfileSheet = true
        state.handle(route.url)
        state.handle(route.url)
        #expect(messages.count == 2)
        state.profileDismissed()
        state.profileDismissed()
        #expect(Set(messages).count == 3)
        #expect(messages.count == 3)
        #expect(messages.allSatisfy { $0.contains(route.rawValue) && !$0.contains("://") })
    }

    @Test func rejectedLinksStayPrivateAndOnlyLatestDeferredRouteCompletes() throws {
        var state = WateredNavigationState()
        var messages: [String] = []
        state.logRoute = { messages.append($0) }
        state.isShowingProfileSheet = true
        state.handle(WidgetRoute.addDrink.url)
        state.handle(WidgetRoute.today.url)
        state.handle(try #require(URL(string: "watered://widget/add-drink?private=secret")))
        state.handle(try #require(URL(string: "https://private.invalid/secret")))
        state.profileDismissed()
        #expect(!state.isShowingAddDrinkSheet)
        try #require(messages.count == 5)
        #expect(messages[1].contains("add-drink") && messages[1].contains("today"))
        #expect(messages[2] == messages[3])
        #expect(messages[4].contains("today") && !messages[4].contains("add-drink"))
        #expect(messages.allSatisfy { !$0.contains("secret") && !$0.contains("private") && !$0.contains("://") })
    }
    #endif

    // MARK: - Submission Attribution

    @Test func failedSaveRetryPreservesDraftAndRecordsExactlyOneSuccess() throws {
        var state = WateredNavigationState()
        let store = WateredStore()
        let analytics = WidgetRecordingAnalytics()
        let handler = DrinkSubmissionHandler(store: store, analytics: analytics)
        state.handle(WidgetRoute.addDrink.url)
        state.addDrinkDraft = draft
        state.isShowingAddDrinkSheet = false // Dismissal and reopening emit no drink_added.
        state.openAddDrink()
        #expect(analytics.events.isEmpty)
        let entry = DrinkEntryFixture.make(drinkID: "still-water", drinkName: "Water", hydrationRule: .ratio(1),
                                           amount: DrinkAmount(value: 500, unit: .milliliters), date: .now)
        enum SaveFailure: Error { case failed }
        do {
            try handler.submit(entry, method: state.submissionMethod(for: .form)) { _ in throw SaveFailure.failed }
            Issue.record("Expected failed persistence")
        } catch is SaveFailure {}
        #expect(store.entries.isEmpty)
        #expect(analytics.events.isEmpty)
        #expect(state.addDrinkDraft == draft)
        #expect(state.draftMethod == .widget)
        state.handle(WidgetRoute.today.url)
        state.handle(WidgetRoute.addDrink.url)
        var saves = 0
        try handler.submit(entry, method: state.submissionMethod(for: .form)) { _ in
            #expect(store.entries.isEmpty)
            #expect(analytics.events.isEmpty)
            saves += 1
        }
        state.didSave(method: .form)
        #expect(saves == 1)
        #expect(store.entries.count == 1)
        #expect(analytics.events == [.drinkAdded(method: .widget)])
        #expect(state.addDrinkDraft == nil)
        #expect(state.draftMethod == nil)
        #expect(!state.isShowingAddDrinkSheet)
        state.openAddDrink()
        #expect(state.draftMethod == .form)
    }

    @Test func recentSaveDoesNotConsumeRetainedWidgetDraft() {
        var state = WateredNavigationState()
        state.openAddDrink(method: .widget)
        state.addDrinkDraft = draft
        state.isShowingAddDrinkSheet = false
        state.didSave(method: .recent)
        #expect(state.addDrinkDraft == draft)
        #expect(state.draftMethod == .widget)
    }
}

@MainActor
private final class WidgetRecordingAnalytics: AnalyticsClient {
    var events: [AnalyticsEvent] = []
    func track(_ event: AnalyticsEvent) { events.append(event) }
}
