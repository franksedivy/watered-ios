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

    // MARK: - Drink Details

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

    // GIVEN one default 330 ml water in Stats,
    // WHEN the deletion confirmation is dismissed,
    // THEN detail stays open, history retains the drink and Today still shows 330 ml.
    @MainActor
    func testCancellingDrinkDeletionKeepsTheDrink() throws {
        let app = launchIsolatedApp()
        logDefaultWater(in: app)
        let total = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(total.wait(for: \.label, toEqual: "330 ml", timeout: 3))

        app.tabBars.buttons["Stats"].tap()
        let rows = app.buttons.matching(identifier: "statsDrinkEntryLink")
        let row = rows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()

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
            "The dismissal tap must be outside the confirmation dialog"
        )
        dismissalPoint.tap()

        XCTAssertTrue(confirmationDialog.waitForNonExistence(timeout: 3))
        XCTAssertTrue(deleteButton.exists, "Cancelling should keep the detail open")

        let back = app.navigationBars["Still water"].buttons.firstMatch
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 3))
        back.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(row.label.contains("Still water"))
        XCTAssertTrue(row.label.contains("330 ml"))

        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(total.wait(for: \.label, toEqual: "330 ml", timeout: 3))
    }
}

// MARK: - Isolated History

extension XCTestCase {
    @MainActor
    func launchIsolatedApp() -> XCUIApplication {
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
    func selectWaterCategory(in app: XCUIApplication) {
        let water = app.scrollViews["addDrinkCategoryScrollView"]
            .buttons["addDrinkCategoryScrollView.water"]
        XCTAssertTrue(water.wait(for: \.isHittable, toEqual: true, timeout: 10))
        water.tap()
        XCTAssertTrue(water.wait(for: \.isSelected, toEqual: true, timeout: 10))
    }

    @MainActor
    func logDefaultWater(in app: XCUIApplication) {
        let add = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
        add.tap()
        selectWaterCategory(in: app)
        let submit = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submit.wait(for: \.isHittable, toEqual: true, timeout: 3))
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 3))
    }
}
