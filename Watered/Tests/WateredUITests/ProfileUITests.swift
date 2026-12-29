//
//  ProfileUITests.swift
//  Watered
//
//  Created by Frank Sedivy on 27/09/2026.
//

import XCTest

final class ProfileUITests: XCTestCase {
    // GIVEN a logged drink and the default 2700 ml target on Today,
    // WHEN the goal changes three times and Done dismisses Profile,
    // THEN Today displays the final 3000 ml target.
    @MainActor
    func testDismissingProfileCommitsFinalGoal() throws {
        continueAfterFailure = false
        let app = launchIsolatedApp()
        logDefaultWater(in: app)
        XCTAssertTrue(app.staticTexts["Daily goal: 2700 ml"].waitForExistence(timeout: 3))

        let profileButton = app.buttons["profileButton"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 3))
        profileButton.tap()

        let goalText = app.staticTexts["dailyHydrationGoalText"]
        XCTAssertTrue(goalText.waitForExistence(timeout: 3))
        XCTAssertEqual(goalText.label, "Daily goal: 2700 ml")

        let incrementButton = app.steppers["dailyHydrationGoalStepper"]
            .buttons["dailyHydrationGoalStepper-Increment"]
        XCTAssertTrue(incrementButton.waitForExistence(timeout: 3))

        incrementButton.tap()
        incrementButton.tap()
        incrementButton.tap()

        XCTAssertTrue(
            goalText.wait(for: \.label, toEqual: "Daily goal: 3000 ml", timeout: 3)
        )

        let profileNavigationBar = app.navigationBars["Profile"]
        XCTAssertTrue(profileNavigationBar.waitForExistence(timeout: 3))
        let doneButton = profileNavigationBar.buttons["profileDoneButton"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 3))
        doneButton.tap()
        XCTAssertTrue(profileNavigationBar.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Daily goal: 3000 ml"].waitForExistence(timeout: 3))
    }
}
