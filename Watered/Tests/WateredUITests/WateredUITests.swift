//
//  WateredUITests.swift
//  WateredUITests
//
//  Created by Frank Sedivy on 26/06/2026.
//

import XCTest

final class WateredUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }
    
    // MARK: - Test Helpers
    //
    // Purpose:
    // Launches the app with predictable starting conditions for UI flow tests.
    //
    // Returns:
    // The launched applicaiton, ready for the test to interact with.
    //
    // Behavior:
    // Uses an empty in-memory store and an English/UK locale so previous
    // drinks and settings cannot affect tests that expect millilitre values.
    @MainActor
    private func launchIsolatedApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestingInMemory",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_GB"
        ]
        app.launch()
        return app
    }

    // Chooses Water explicitly so form-submission tests do not rely on a starting category.
    @MainActor
    private func selectWaterCategory(in app: XCUIApplication) {
        let water = app.scrollViews["addDrinkCategoryScrollView"]
            .buttons["addDrinkCategoryScrollView.water"]
        XCTAssertTrue(water.wait(for: \.isHittable, toEqual: true, timeout: 10))
        water.tap()
        XCTAssertTrue(water.wait(for: \.isSelected, toEqual: true, timeout: 10))
    }

    // Reveals a detail row through bounded scrolling as the inspection data grows.
    @MainActor
    private func revealDrinkDetailElement(_ element: XCUIElement, in app: XCUIApplication) {
        let list = app.descendants(matching: .any)
            .matching(identifier: "statsDrinkEntryDetailList").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        for _ in 0..<6 {
            if element.exists && element.isHittable {
                return
            }
            list.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable)
    }

    // MARK: - Logging and History

    // GIVEN an empty history on Today,
    // WHEN two 250 ml waters are logged and one deletion is confirmed in Stats,
    // THEN Today goes from 250 to 500 and back to 250 ml, with one water left in Stats.
    @MainActor
    func testDeletingOneOfTwoIdenticalDrinksKeepsTheOther() throws {
        let app = launchIsolatedApp()
        XCTAssertTrue(app.otherElements["todayScreen"].waitForExistence(timeout: 3))
        let addDrinkButton = app.buttons["addDrinkActionButton"]
        let submitButton = app.buttons["addDrinkSubmitButton"]
        let total = app.staticTexts["todayTotalAmountText"]

        for expectedTotal in ["250 ml", "500 ml"] {
            XCTAssertTrue(addDrinkButton.wait(for: \.isHittable, toEqual: true, timeout: 3))
            addDrinkButton.tap()
            selectWaterCategory(in: app)

            let volume = app.pickerWheels.firstMatch
            XCTAssertTrue(volume.waitForExistence(timeout: 3))
            volume.adjust(toPickerWheelValue: "250 ml")
            XCTAssertEqual(volume.value as? String, "250 ml")
            XCTAssertTrue(submitButton.wait(for: \.isHittable, toEqual: true, timeout: 3))
            submitButton.tap()
            XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))
            XCTAssertTrue(total.waitForExistence(timeout: 3))
            XCTAssertTrue(total.wait(for: \.label, toEqual: expectedTotal, timeout: 3))
        }

        let statsTab = app.tabBars.buttons["Stats"]
        XCTAssertTrue(statsTab.wait(for: \.isHittable, toEqual: true, timeout: 3))
        statsTab.tap()

        let historyRows = app.buttons.matching(identifier: "statsDrinkEntryLink")
        let first = historyRows.element(boundBy: 0)
        let second = historyRows.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 3))
        XCTAssertEqual(historyRows.count, 2)
        for row in [first, second] {
            XCTAssertTrue(row.label.contains("Still water"))
            XCTAssertTrue(row.label.contains("250 ml"))
        }
        first.tap()

        let deleteButton = app.buttons["deleteDrinkButton"]
        revealDrinkDetailElement(deleteButton, in: app)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3))
        deleteButton.tap()

        let confirmationDialog = app.sheets["Delete this drink?"]
        XCTAssertTrue(confirmationDialog.waitForExistence(timeout: 3))

        // The confirmation action exposes nested buttons with the same identifier.
        // Select the inner button rather than its accessibility wrapper.
        let confirmButton = confirmationDialog.buttons
            .matching(identifier: "confirmDeleteDrinkButton")
            .children(matching: .button)
            .element

        XCTAssertTrue(confirmButton.waitForExistence(timeout: 3))
        confirmButton.tap()

        XCTAssertTrue(deleteButton.waitForNonExistence(timeout: 3))
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        XCTAssertTrue(second.waitForNonExistence(timeout: 3))
        XCTAssertEqual(historyRows.count, 1)
        XCTAssertTrue(first.label.contains("Still water"))
        XCTAssertTrue(first.label.contains("250 ml"))

        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(total.wait(for: \.label, toEqual: "250 ml", timeout: 3))
    }

    // Given an empty history, when a drink is logged and its recent shortcut
    // is tapped in the long-press menu, then another drink is added without opening the sheet.
    @MainActor
    func testAddingRecentDrinkUpdatesTodayTotalAmount() throws {
        let app = launchIsolatedApp()
        
        let addDrinkButton = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(addDrinkButton.waitForExistence(timeout: 3))
        addDrinkButton.press(forDuration: 1)
        let emptyRecents = app.buttons["No recent drinks yet"]
        XCTAssertTrue(emptyRecents.waitForExistence(timeout: 5))
        XCTAssertFalse(emptyRecents.isEnabled)
        XCTAssertFalse(app.buttons["330 ml of Still water"].exists)
        // Dismiss the context menu without selecting an action.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(emptyRecents.waitForNonExistence(timeout: 3))
        addDrinkButton.tap()
        selectWaterCategory(in: app)
        
        let submitButton = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout:3))
        
        // Create the history that the recent-drink shortcut will use.
        submitButton.tap()
        XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))
        
        let totalAmountText = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(totalAmountText.waitForExistence(timeout: 3))
        XCTAssertTrue(
            totalAmountText.wait(for: \.label, toEqual: "330 ml", timeout: 3),
            "The first drink should bring today's total to 330 ml"
        )
        
        addDrinkButton.press(forDuration: 1)
        // Native context-menu actions expose their visible label, not the SwiftUI identifier.
        let recent = app.buttons["330 ml of Still water"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.tap()
        XCTAssertFalse(submitButton.exists, "Repeating from the menu should not open the form")
        XCTAssertTrue(
            totalAmountText.wait(for: \.label, toEqual: "660 ml", timeout: 3),
            "Repeating the 330 ml drink should bring today's total to 660 ml"
        )
    }
    
    // GIVEN a catalogue drink selected by ID, when it is submitted and opened in Stats,
    // THEN the sheet closes and the captured catalogue name appears in its saved detail.
    @MainActor
    func testSelectingCatalogueDrinkStoresItsName() throws {
        let app = launchIsolatedApp()
        let addButton = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 3))
        XCTAssertTrue(addButton.wait(for: \.isHittable, toEqual: true, timeout: 3))
        addButton.tap()
        selectWaterCategory(in: app)

        let sparklingWater = app.buttons["addDrinkTypeScrollView.sparkling-water"]
        XCTAssertTrue(sparklingWater.waitForExistence(timeout: 3))
        XCTAssertTrue(sparklingWater.wait(for: \.isHittable, toEqual: true, timeout: 3))
        sparklingWater.tap()
        XCTAssertTrue(
            sparklingWater.wait(for: \.isSelected, toEqual: true, timeout: 3),
            app.debugDescription
        )

        let submitButton = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout: 3))
        submitButton.tap()
        XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))

        app.tabBars.buttons["Stats"].tap()
        let historyRow = app.buttons.matching(identifier: "statsDrinkEntryLink").firstMatch
        XCTAssertTrue(historyRow.waitForExistence(timeout: 3))
        historyRow.tap()
        XCTAssertTrue(app.navigationBars["Sparkling water"].waitForExistence(timeout: 3))

        let ratio = app.descendants(matching: .any)
            .matching(identifier: "statsHydrationRatio").firstMatch
        revealDrinkDetailElement(ratio, in: app)
        XCTAssertTrue(ratio.label.contains("100%"))

        let schema = app.descendants(matching: .any)
            .matching(identifier: "statsCatalogueSchemaVersion").firstMatch
        revealDrinkDetailElement(schema, in: app)
        XCTAssertFalse(schema.label.contains("Not recorded"))
    }

    // Given a saved drink, when deletion is cancelled from its detail screen,
    // then the detail remains open and Today's total stays unchanged.
    @MainActor
    func testCancellingDrinkDeletionKeepsTheDrink() throws {
        let app = launchIsolatedApp()
        
        let addDrinkButton = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(addDrinkButton.waitForExistence(timeout: 3))
        addDrinkButton.tap()
        selectWaterCategory(in: app)
        
        let submitButton = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout:3))
        submitButton.tap()
        XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))
        
        let totalAmountText = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(
            totalAmountText.wait(for: \.label, toEqual: "330 ml", timeout: 3)
        )
        
        app.tabBars.buttons["Stats"].tap()
        
        let historyRow = app.buttons
            .matching(identifier: "statsDrinkEntryLink")
            .element
        XCTAssertTrue(historyRow.waitForExistence(timeout: 3))
        historyRow.tap()
        
        let deleteButton = app.buttons["deleteDrinkButton"]
        revealDrinkDetailElement(deleteButton, in: app)
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 3))
        deleteButton.tap()
        
        let confirmationDialog = app.sheets["Delete this drink?"]
        XCTAssertTrue(confirmationDialog.waitForExistence(timeout: 3))
        
        let dismissalPoint = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)
        )
        XCTAssertFalse(
            confirmationDialog.frame.contains(dismissalPoint.screenPoint),
            "The dismissal tap must be outside the conifmration dialog"
        )
        dismissalPoint.tap()
        
        XCTAssertTrue(confirmationDialog.waitForNonExistence(timeout: 3))
        XCTAssertTrue(deleteButton.exists, "Cancelling should keep the detail open")
        
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(
            totalAmountText.wait(for: \.label, toEqual: "330 ml", timeout: 3)
        )
    }
    
    // GIVEN two saved drinks with a shortcut in the long-press Recents menu,
    // THEN confirming a history reset closes Profile, empties Stats and removes that shortcut.
    @MainActor
    func testDeletingAllDrinksClearsHistoryAndRecents() throws {
        
        let app = launchIsolatedApp()
        let addDrinkButton = app.buttons["addDrinkActionButton"]
        let submitButton = app.buttons["addDrinkSubmitButton"]

        for _ in 0..<2 {
            XCTAssertTrue(addDrinkButton.waitForExistence(timeout: 3))
            addDrinkButton.tap()
            selectWaterCategory(in: app)
            XCTAssertTrue(submitButton.waitForExistence(timeout: 3))
            submitButton.tap()
            XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))
        }

        let totalAmountText = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(
            totalAmountText.wait(for: \.label, toEqual: "660 ml", timeout: 3)
        )

        addDrinkButton.press(forDuration: 1)
        let recent = app.buttons["330 ml of Still water"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        XCTAssertTrue(recent.isEnabled)
        // Establish a populated menu, then dismiss without adding another drink.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(recent.waitForNonExistence(timeout: 3))

        let profileButton = app.buttons["profileButton"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 3))
        profileButton.tap()

        let resetButton = app.buttons["deleteAllDrinksButton"]
        XCTAssertTrue(resetButton.waitForExistence(timeout: 3))
        resetButton.tap()

        let confirmationDialog = app.sheets["Delete all drinks?"]
        XCTAssertTrue(confirmationDialog.waitForExistence(timeout: 3))

        // Target the inner action button in the native confirmation hierarchy.
        let confirmButton = confirmationDialog.buttons
            .matching(identifier: "confirmDeleteAllDrinksButton")
            .children(matching: .button)
            .element 
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 3))
        confirmButton.tap()

        XCTAssertTrue(resetButton.waitForNonExistence(timeout: 3))
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(
            app.staticTexts["No persisted drinks yet"].waitForExistence(timeout: 3)
        )

        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(addDrinkButton.wait(for: \.isHittable, toEqual: true, timeout: 3))
        addDrinkButton.press(forDuration: 1)
        let emptyRecents = app.buttons["No recent drinks yet"]
        XCTAssertTrue(emptyRecents.waitForExistence(timeout: 5))
        XCTAssertFalse(emptyRecents.isEnabled)
        XCTAssertFalse(recent.exists, "Reset must remove the previously available shortcut.")
    }
    
    // Given a saved drink and customised profile settings, when history is
    // deleted, then the selected unit and hydration goal remain unchanged.
    @MainActor
    func testDeletingAllDrinksPreservesProfileSettings() throws {
        let app = launchIsolatedApp()

        let addDrinkButton = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(addDrinkButton.waitForExistence(timeout: 3))
        addDrinkButton.tap()
        selectWaterCategory(in: app)

        let submitButton = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout: 3))
        submitButton.tap()
        XCTAssertTrue(submitButton.waitForNonExistence(timeout: 3))

        let profileButton = app.buttons["profileButton"]
        XCTAssertTrue(profileButton.waitForExistence(timeout: 3))
        profileButton.tap()

        let selectedUnit = app.segmentedControls["displayUnitPicker"]
            .buttons["US fl oz"]
        XCTAssertTrue(selectedUnit.waitForExistence(timeout: 3))
        selectedUnit.tap()
        XCTAssertTrue(selectedUnit.isSelected)

        let goalText = app.staticTexts["dailyHydrationGoalText"]
        XCTAssertTrue(goalText.waitForExistence(timeout: 3))
        let originalGoal = goalText.label

        let goalStepper = app.steppers["dailyHydrationGoalStepper"]
        
        let incrementButton = goalStepper.buttons["dailyHydrationGoalStepper-Increment"]
        XCTAssertTrue(incrementButton.waitForExistence(timeout: 3))
        incrementButton.tap()
        XCTAssertNotEqual(goalText.label, originalGoal)
        let selectedGoal = goalText.label

        let resetButton = app.buttons["deleteAllDrinksButton"]
        resetButton.tap()

        let confirmationDialog = app.sheets["Delete all drinks?"]
        XCTAssertTrue(confirmationDialog.waitForExistence(timeout: 3))

        // Select the inner button exposed by the confirmation action.
        let confirmButton = confirmationDialog.buttons
            .matching(identifier: "confirmDeleteAllDrinksButton")
            .children(matching: .button)
            .element
        XCTAssertTrue(confirmButton.waitForExistence(timeout: 3))
        confirmButton.tap()
        XCTAssertTrue(resetButton.waitForNonExistence(timeout: 3))

        // Reopen Profile and check the customised settings survived.
        profileButton.tap()
        XCTAssertTrue(selectedUnit.waitForExistence(timeout: 3))
        XCTAssertTrue(selectedUnit.isSelected)
        XCTAssertTrue(
            goalText.wait(for: \.label, toEqual: selectedGoal, timeout: 3)
        )
    }
    
//    @MainActor
//    func testLaunchPerformance() throws {
//        // This measures how long it takes to launch your application.
//        measure(metrics: [XCTApplicationLaunchMetric()]) {
//            XCUIApplication().launch()
//        }
//    }
}
