import XCTest

/// Isolated storage and fake permissions only; never opens a real Health authorization sheet.
final class HealthSyncUITests: XCTestCase {
    // GIVEN separate write permissions and sync initially off,
    // WHEN sync is enabled, permissions are reviewed and Health settings are reopened,
    // THEN the preference stays on and each type retains its own permission.
    @MainActor
    func testMixedPermissionsAndPreferenceSurviveReopening() {
        let app = openHealth("mixed")
        let toggle = app.switches["healthSyncToggle"]
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["healthReviewPermissions"].exists)
        XCTAssertFalse(app.buttons["healthSyncRetry"].exists)
        XCTAssertFalse(app.buttons["healthExportStatusLink"].exists)

        tapToggle(toggle)
        assertEventually(toggle, "value == %@", "1")
        let review = app.buttons["healthReviewPermissions"]
        reveal(review, in: app)
        review.tap()
        checkMixedPermissions(in: app)

        app.navigationBars["Apple Health"].buttons.firstMatch.tap()
        openHealthSettings(in: app)
        assertEventually(toggle, "value == %@", "1")
        checkMixedPermissions(in: app)
    }

    // GIVEN blocked cleanup with sync off,
    // WHEN cleanup is retried and privacy information is opened,
    // THEN sync stays off and the information screen contains no recovery controls.
    @MainActor
    func testBlockedCleanupRemainsReachableWhileSyncIsOff() {
        let app = openHealth("cleanup")
        XCTAssertEqual(app.switches["healthSyncToggle"].value as? String, "0")
        let blocked = app.staticTexts["Deleted from Watered. To remove its Apple Health data, restore permission or delete it in Health."]
        reveal(blocked, in: app)
        XCTAssertTrue(blocked.exists)
        let retry = app.buttons["healthCleanupRetry"]
        reveal(retry, in: app)
        retry.tap()
        reveal(app.switches["healthSyncToggle"], in: app, upwards: false)
        XCTAssertEqual(app.switches["healthSyncToggle"].value as? String, "0")
        reveal(app.buttons["healthSyncInformation"], in: app)
        app.buttons["healthSyncInformation"].tap()
        XCTAssertTrue(app.staticTexts["About syncing"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["healthManagePermissions"].exists)
        XCTAssertFalse(app.buttons["healthCleanupRetry"].exists)
    }

    // MARK: - Isolated Health Settings

    /// Opens the production screen against a fake client and a disposable store.
    @MainActor
    private func openHealth(_ scenario: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemory", "-uiTestingHealth=\(scenario)", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launchArguments += ["-UIPreferredContentSizeCategoryName",
                                "UICTContentSizeCategoryL"]
        app.launch()
        let profile = app.buttons["profileButton"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        openHealthSettings(in: app)
        return app
    }

    @MainActor
    private func openHealthSettings(in app: XCUIApplication) {
        let link = app.buttons["Apple Health"]
        reveal(link, in: app)
        link.tap()
        let toggle = app.switches["healthSyncToggle"]
        XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    }

    @MainActor
    private func checkMixedPermissions(in app: XCUIApplication) {
        for (type, value) in [("water", "Allowed"), ("caffeine", "Not allowed"), ("alcohol", "Not requested")] {
            let permission = app.descendants(matching: .any)["healthPermission-\(type)"].firstMatch
            assertEventually(permission, "value == %@", value)
        }
        XCTAssertFalse(app.staticTexts["Connected"].exists)
    }

    /// SwiftUI exposes the full labelled row as a switch. Tap its trailing control,
    /// since tapping the label's centre does not operate the native switch on iOS 27.2.
    @MainActor
    private func tapToggle(_ toggle: XCUIElement) {
        XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    /// Waits for asynchronous presentation without depending on SwiftUI's label separator.
    @MainActor
    private func assertEventually(_ element: XCUIElement, _ format: String, _ value: String) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    /// Brings controls clear of navigation chrome before tapping. XCTest can report
    /// a Form button as hittable even when its centre lies behind the navigation bar.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = true, maxSwipes: Int = 10) {
        for _ in 0..<maxSwipes {
            var scrollUp = upwards
            if element.exists {
                let centre = element.frame.midY
                let top = app.navigationBars.firstMatch.frame.maxY + 10
                let bottom = app.frame.maxY - 35
                let isControl = element.elementType == .button || element.elementType == .switch
                if element.isHittable && (!isControl || (centre > top && centre < bottom)) { return }
                if isControl { scrollUp = centre >= bottom }
            }
            if scrollUp { app.swipeUp() } else { app.swipeDown() }
        }
        XCTFail("Could not reach \(element)")
    }
}
