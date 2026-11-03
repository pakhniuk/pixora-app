import XCTest
final class PixoraUITests: XCTestCase {
    func testReviewAndAutomaticNextGroup() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: 10))
        app.buttons["group-demo-0"].tap()
        XCTAssertEqual(app.staticTexts["review-title"].label, "By the lake")
        app.buttons["preview-1"].tap()
        app.buttons["keep-photo"].tap()
        app.buttons["finish-group"].tap()
        app.buttons["Back to your picks"].tap()
        XCTAssertEqual(app.staticTexts["review-title"].label, "By the lake")
        app.buttons["finish-group"].tap()
        app.buttons["confirm-delete"].tap()
        XCTAssertTrue(app.staticTexts["Evening walk"].waitForExistence(timeout: 5))
        app.buttons["finish-group"].tap()
        app.buttons["confirm-delete"].tap()
        XCTAssertTrue(app.staticTexts["Mountain weekend"].waitForExistence(timeout: 5))
        app.buttons["finish-group"].tap()
        app.buttons["confirm-delete"].tap()
        XCTAssertTrue(app.staticTexts["all-caught-up"].waitForExistence(timeout: 5))
    }
    func testZeroSelectionAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.textFields.firstMatch.exists)
        app.buttons["Done"].tap()
        app.buttons["group-demo-0"].tap()
        app.buttons["keep-photo"].tap()
        XCTAssertFalse(app.buttons["finish-group"].isEnabled)
    }
}
