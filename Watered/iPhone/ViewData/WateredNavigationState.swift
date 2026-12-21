import Foundation

/// Session-only navigation and draft provenance. Link handling has no persistence or Health effects.
struct WateredNavigationState {
    enum Tab: String { case today = "Today", stats = "Stats" }
    var selectedTab: Tab = .today
    var isShowingAddDrinkSheet = false
    var isShowingProfileSheet = false
    var addDrinkDraft: AddDrinkSheetDraft?
    private(set) var draftMethod: AddDrinkSubmissionMethod?
    private var pendingRoute: WidgetRoute?

    mutating func openAddDrink(method: AddDrinkSubmissionMethod = .form) {
        // An open, even untouched form owns its original attribution until successfully saved.
        if draftMethod == nil { draftMethod = addDrinkDraft == nil ? method : .form }
        isShowingAddDrinkSheet = true
    }

    @discardableResult
    mutating func handle(_ url: URL) -> Bool {
        guard let route = WidgetRoute(url: url) else { return false }
        selectedTab = .today
        if isShowingProfileSheet || pendingRoute != nil {
            pendingRoute = route
            isShowingProfileSheet = false
        } else if route == .addDrink {
            openAddDrink(method: .widget)
        }
        return true
    }

    /// Wait for Profile's normal goal commit and sheet dismissal before presenting another sheet.
    mutating func profileDismissed() {
        let route = pendingRoute
        pendingRoute = nil
        if route == .addDrink {
            openAddDrink(method: .widget)
        }
    }

    func submissionMethod(for method: AddDrinkSubmissionMethod) -> AddDrinkSubmissionMethod {
        method == .recent ? .recent : (draftMethod ?? .form)
    }

    mutating func didSave(method: AddDrinkSubmissionMethod) {
        // A shortcut does not consume an unrelated retained form.
        guard method != .recent else { return }
        addDrinkDraft = nil
        draftMethod = nil
        isShowingAddDrinkSheet = false
    }
}
