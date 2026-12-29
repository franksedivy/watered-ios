import XCTest

@MainActor
final class AddDrinkUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    // MARK: - Logging and Saved Details

    // GIVEN empty recents followed by a 500 ml decaf latte with three shots,
    // WHEN the drink is repeated from the long-press menu,
    // THEN Today shows 1000 ml without opening the form and Stats retains the preparation.
    func testRepeatingRecentDrinkPreservesVolumeAndPreparation() {
        let app = launchApp()
        let add = app.buttons["addDrinkActionButton"]
        add.press(forDuration: 1)
        let empty = app.buttons["No recent drinks yet"]
        XCTAssertTrue(empty.waitForExistence(timeout: timeout))
        XCTAssertFalse(empty.isEnabled)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(empty.waitForNonExistence(timeout: timeout))

        openForm(in: app)
        prepareLatte(in: app, extraShot: true)
        save(in: app)
        let total = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(total.wait(for: \.label, toEqual: "500 ml", timeout: timeout))
        add.press(forDuration: 1)
        let recent = app.buttons["500 ml of Latte (Decaf), 3 shots"]
        XCTAssertTrue(recent.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        recent.tap()
        XCTAssertTrue(recent.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(total.wait(for: \.label, toEqual: "1000 ml", timeout: timeout))
        XCTAssertFalse(app.buttons["addDrinkSubmitButton"].exists)

        let rows = historyRows(in: app, expectedCount: 2)
        for row in rows.allElementsBoundByIndex {
            XCTAssertTrue(row.label.contains("Latte"))
            XCTAssertTrue(row.label.contains("500 ml"))
        }
        rows.firstMatch.tap()
        checkDecafDetail(in: app, shots: 3)
    }

    // GIVEN a manually selected 500 ml serving,
    // WHEN a two-shot decaf latte is saved and opened in Stats,
    // THEN the name, serving, preparation and estimated caffeine match the saved drink.
    func testLoggingPreparedDrinkPreservesSavedDetails() {
        let app = launchApp()
        openForm(in: app)
        let water = app.buttons["addDrinkCategoryScrollView.water"]
        XCTAssertTrue(water.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        water.tap()
        let stillWater = app.buttons["addDrinkTypeScrollView.still-water"]
        XCTAssertTrue(stillWater.wait(for: \.isSelected, toEqual: true, timeout: timeout))
        prepareLatte(in: app, extraShot: false)
        XCTAssertFalse(stillWater.exists)
        save(in: app)
        let row = historyRows(in: app, expectedCount: 1).firstMatch
        XCTAssertTrue(row.label.contains("Latte"))
        XCTAssertTrue(row.label.contains("500 ml"))
        row.tap()
        checkDecafDetail(in: app, shots: 2)
        let detail = app.collectionViews["statsDrinkEntryDetailList"]
        XCTAssertTrue(detail.staticTexts["statsDrinkAmount"].label.contains("500 ml"))
        XCTAssertTrue(detail.staticTexts["statsCaffeineAmount"].label.contains("10 mg"))
    }

    // MARK: - Drafts and Recovery

    // GIVEN a 500 ml decaf latte with three shots,
    // WHEN the form is dismissed, reopened and saved,
    // THEN the choices survive dismissal and the next form starts empty.
    func testDismissedDraftRestoresAndSuccessfulSaveClearsIt() {
        let app = launchApp()
        openForm(in: app)
        prepareLatte(in: app, extraShot: true)
        dismissAddDrinkSheet(in: app)
        openForm(in: app)
        checkDraft(in: app)
        save(in: app)
        openForm(in: app)
        let submit = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submit.waitForExistence(timeout: timeout))
        XCTAssertFalse(submit.isEnabled)
        let categories = app.scrollViews["addDrinkCategoryScrollView"].buttons
        XCTAssertGreaterThan(categories.count, 0)
        for category in categories.allElementsBoundByIndex {
            XCTAssertFalse(category.isSelected)
        }
        XCTAssertFalse(app.scrollViews["addDrinkTypeScrollView"].exists)
        XCTAssertEqual(app.pickerWheels.firstMatch.value as? String, "330 ml")
    }

    // GIVEN a prepared drink and an injected first-save failure,
    // WHEN the error is acknowledged and the unchanged form is submitted again,
    // THEN the choices survive and exactly one 500 ml drink appears in history.
    func testFailedDrinkSavePreservesDraftAndRetriesExactlyOnce() {
        let app = launchApp(failFirstSave: true)
        openForm(in: app)
        prepareLatte(in: app, extraShot: true)
        app.buttons["addDrinkSubmitButton"].tap()
        let alert = app.alerts["Could not save your drink"]
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: timeout))
        checkDraft(in: app)
        save(in: app)
        let total = app.staticTexts["todayTotalAmountText"]
        XCTAssertTrue(total.wait(for: \.label, toEqual: "500 ml", timeout: timeout))
        let row = historyRows(in: app, expectedCount: 1).firstMatch
        XCTAssertTrue(row.label.contains("Latte"))
        XCTAssertTrue(row.label.contains("500 ml"))
    }

    // MARK: - Isolated Form

    private func launchApp(failFirstSave: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemory", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        if failFirstSave { app.launchArguments.append("-uiTestingFailFirstDrinkSave") }
        app.launch()
        XCTAssertTrue(app.buttons["addDrinkActionButton"].wait(for: \.isHittable, toEqual: true, timeout: timeout))
        return app
    }

    private func openForm(in app: XCUIApplication) {
        let add = app.buttons["addDrinkActionButton"]
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        add.tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: timeout))
    }

    private func prepareLatte(in app: XCUIApplication, extraShot: Bool) {
        let wheel = app.pickerWheels.firstMatch
        wheel.adjust(toPickerWheelValue: "500 ml")
        let coffee = app.buttons["addDrinkCategoryScrollView.coffee"]
        XCTAssertTrue(coffee.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        coffee.tap()
        let latte = app.buttons["addDrinkTypeScrollView.latte"]
        XCTAssertTrue(latte.wait(for: \.isSelected, toEqual: true, timeout: timeout))
        let decaf = app.switches["addDrinkDecafToggle"]
        XCTAssertTrue(decaf.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        decaf.tap()
        let shots = app.steppers["addDrinkShotStepper"]
        if extraShot { shots.buttons["addDrinkShotStepper-Increment"].tap() }
        XCTAssertEqual(shots.value as? String, extraShot ? "3" : "2")
        XCTAssertEqual(wheel.value as? String, "500 ml")
    }

    private func checkDraft(in app: XCUIApplication) {
        let decaf = app.switches["addDrinkDecafToggle"]
        XCTAssertTrue(decaf.waitForExistence(timeout: timeout))
        XCTAssertEqual(decaf.value as? String, "1")
        XCTAssertEqual(app.steppers["addDrinkShotStepper"].value as? String, "3")
        XCTAssertEqual(app.pickerWheels.firstMatch.value as? String, "500 ml")
        XCTAssertTrue(app.buttons["addDrinkTypeScrollView.latte"].isSelected)
    }

    private func save(in app: XCUIApplication) {
        let submit = app.buttons["addDrinkSubmitButton"]
        XCTAssertTrue(submit.wait(for: \.isHittable, toEqual: true, timeout: timeout))
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: timeout))
    }

    private func dismissAddDrinkSheet(in app: XCUIApplication) {
        let submit = app.buttons["addDrinkSubmitButton"]
        for _ in 0..<3 {
            let grabber = app.buttons["Sheet Grabber"]
            XCTAssertTrue(grabber.waitForExistence(timeout: 5))
            grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo:
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            if submit.waitForNonExistence(timeout: 2) { return }
        }
        XCTFail("Dragging the sheet grabber should dismiss Add drink.")
    }

    // MARK: - Stats

    private func historyRows(in app: XCUIApplication, expectedCount: Int) -> XCUIElementQuery {
        app.tabBars.buttons["Stats"].tap()
        let rows = app.collectionViews["statsDrinkHistoryList"].buttons.matching(identifier: "statsDrinkEntryLink")
        XCTAssertTrue(rows.element(boundBy: expectedCount - 1).waitForExistence(timeout: timeout))
        XCTAssertEqual(rows.count, expectedCount)
        return rows
    }

    private func checkDecafDetail(in app: XCUIApplication, shots: Int) {
        let detail = app.collectionViews["statsDrinkEntryDetailList"]
        XCTAssertTrue(detail.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.navigationBars["Latte"].waitForExistence(timeout: timeout))
        XCTAssertTrue(detail.staticTexts["statsCaffeinePreparation"].label.contains("Decaf"))
        XCTAssertTrue(detail.staticTexts["statsCaffeineShotCount"].label.contains(String(shots)))
    }
}
