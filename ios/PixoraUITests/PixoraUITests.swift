import XCTest

final class PixoraUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    private func launch(_ argument: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [argument]
        app.launch()
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: timeout))
        return app
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)", file: file, line: line)
        element.tap()
    }

    private func assertLabel(
        _ element: XCUIElement, _ expected: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)", file: file, line: line)
        XCTAssertEqual(element.label, expected, file: file, line: line)
    }

    private func waitUntilDisabled(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let disabled = NSPredicate(format: "isEnabled == false")
        let expectation = XCTNSPredicateExpectation(predicate: disabled, object: element)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Still enabled: \(element)", file: file, line: line)
    }

    private func openDemoOption(_ app: XCUIApplication) -> XCUIElement {
        tap(app.buttons["Settings"])
        let button = app.buttons["Use demo photos"]
        for _ in 0..<4 where !button.waitForExistence(timeout: 2) { app.swipeUp() }
        return button
    }

    func testReviewAndAutomaticNextGroup() {
        let app = launch("--demo")
        tap(app.buttons["group-demo-0"])
        assertLabel(app.staticTexts["review-title"], "By the lake")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "review-with-decoded-preview"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        tap(app.buttons["preview-1"])
        tap(app.buttons["keep-photo"])
        tap(app.buttons["finish-group"])
        tap(app.buttons["Back to your picks"])
        assertLabel(app.staticTexts["review-title"], "By the lake")
        tap(app.buttons["finish-group"])
        tap(app.buttons["confirm-delete"])
        XCTAssertTrue(app.staticTexts["Evening walk"].waitForExistence(timeout: timeout))
        tap(app.buttons["finish-group"])
        tap(app.buttons["confirm-delete"])
        XCTAssertTrue(app.staticTexts["Mountain weekend"].waitForExistence(timeout: timeout))
        tap(app.buttons["finish-group"])
        tap(app.buttons["confirm-delete"])
        XCTAssertTrue(app.staticTexts["all-caught-up"].waitForExistence(timeout: timeout))
    }

    func testLonePhotoIsNotQueued() {
        let app = launch("--ui-test-seed")
        XCTAssertTrue(app.buttons["group-seed-0"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["group-seed-lone"].exists)
        XCTAssertTrue(app.staticTexts["1 groups ready for review"].exists)
    }

    func testAIFailureCountIsShown() {
        let app = launch("--ui-test-seed")
        assertLabel(
            app.staticTexts["ai-failure-count"], "AI could not compare 2 groups. Their picks have not changed.")
    }

    func testDemoAsksBeforeReplacingRealProgress() {
        let app = launch("--ui-test-seed")
        tap(openDemoOption(app))
        tap(app.alerts.buttons["Cancel"])
        tap(app.buttons["Done"])
        XCTAssertTrue(app.buttons["group-seed-0"].waitForExistence(timeout: timeout))
        tap(openDemoOption(app))
        tap(app.alerts.buttons["Replace"])
        XCTAssertTrue(app.buttons["group-demo-0"].waitForExistence(timeout: timeout))
    }

    func testZeroSelectionAndSettings() {
        let app = launch("--demo")
        tap(app.buttons["Settings"])
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: timeout))
        tap(app.buttons["Done"])
        tap(app.buttons["group-demo-0"])
        tap(app.buttons["keep-photo"])
        waitUntilDisabled(app.buttons["finish-group"])
    }
}
