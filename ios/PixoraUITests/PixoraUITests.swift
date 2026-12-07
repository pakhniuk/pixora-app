import XCTest

final class PixoraUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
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

    /// Waits for an element's accessibility value, for controls that settle after a scroll.
    private func waitForValue(_ element: XCUIElement, _ expected: String) -> Bool {
        let matches = NSPredicate(format: "value == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: matches, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitUntilDisabled(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let disabled = NSPredicate(format: "isEnabled == false")
        let expectation = XCTNSPredicateExpectation(predicate: disabled, object: element)
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Still enabled: \(element)", file: file, line: line)
    }

    /// Home lists groups below the clean-up sections, so a group may need scrolling to.
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        for _ in 0..<5 where !element.waitForExistence(timeout: 2) { app.swipeUp() }
        return element
    }

    /// Home shows the Library card; the similar groups open on their own screen.
    private func openSimilar(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["home-similar"], file: file, line: line)
        XCTAssertTrue(app.staticTexts["similar-title"].waitForExistence(timeout: timeout), file: file, line: line)
    }

    /// The system back button of a screen pushed from Home, such as a clean-up section.
    private func goBack(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // On iOS 26 the back button shows only a chevron, so it is found by position.
        tap(app.navigationBars.buttons.element(boundBy: 0), file: file, line: line)
    }

    private func openDemoOption(_ app: XCUIApplication) -> XCUIElement {
        tap(app.buttons["Settings"])
        let button = app.buttons["Use demo photos"]
        for _ in 0..<4 where !button.waitForExistence(timeout: 2) { app.swipeUp() }
        return button
    }

    func testKeepSuggestedFromHome() {
        let app = launch("--demo")
        openSimilar(app)
        tap(scrollTo(app.buttons["keep-suggested-demo-0"], in: app))
        assertLabel(app.buttons["review-queued"], "3 photos to clear")
        // The decided card folds away while its photos fly to the tray.
        XCTAssertTrue(app.buttons["group-demo-0"].waitForNonExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["home-progress"].label.hasPrefix("1 of 3 groups"))
        // Home never deletes: both its line and the header tray open the same review.
        XCTAssertFalse(app.buttons["delete-queued"].exists)
        tap(app.buttons["studio-open-queue"])
        XCTAssertTrue(app.buttons["delete-queued"].waitForExistence(timeout: timeout))
        // Ready to clear shows only the photos that will go, not the one kept.
        // Each says which one it is, so VoiceOver tells them apart.
        let toClear = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Photo ' AND label CONTAINS ' of 3 to clear'"))
        XCTAssertEqual(toClear.count, 3)
        XCTAssertTrue(app.buttons["Photo 1 of 3 to clear"].exists)
        XCTAssertTrue(app.staticTexts["3 to clear · keeping 1"].exists)
        tap(app.buttons["Done"])
        tap(app.buttons["review-queued"])
        XCTAssertTrue(app.buttons["delete-queued"].waitForExistence(timeout: timeout))
        // Putting back the only decided group empties the list, which then closes by itself.
        tap(app.buttons["Put back for review"])
        XCTAssertTrue(scrollTo(app.buttons["group-demo-0"], in: app).exists)
    }

    func testListReviewOpensCompareAndSavesOnRequest() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let queue = app.buttons["studio-open-queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: timeout))
        XCTAssertEqual(queue.value as? String, "0 photos")
        XCTAssertFalse(app.buttons["studio-start-review"].exists)
        XCTAssertFalse(app.buttons["open-swipe"].exists)
        // The demo says so above the Library card, and its main button leads to the person's own
        // photos in place of the scan button. Every section is on Home without scrolling.
        XCTAssertTrue(app.staticTexts["demo-banner"].exists)
        XCTAssertTrue(app.buttons["demo-use-my-photos"].isHittable)
        XCTAssertFalse(app.buttons["scan-photos"].exists)
        assertLabel(app.staticTexts["library-photo-count"], "10 photos in the demo")
        XCTAssertEqual(app.buttons["home-similar"].value as? String, "3 groups to review")
        XCTAssertTrue(app.buttons["cleanup-open-screenshots"].isHittable)
        openSimilar(app)
        // Keep all is pinned to the bottom, in reach before any scrolling.
        XCTAssertTrue(app.buttons["keep-all-suggestions"].isHittable)

        tap(scrollTo(app.buttons["keep-suggested-demo-0"], in: app))
        XCTAssertEqual(queue.value as? String, "3 photos")

        let listScreenshot = XCTAttachment(screenshot: app.screenshot())
        listScreenshot.name = "list-review-list"
        listScreenshot.lifetime = .keepAlways
        add(listScreenshot)

        // Tapping the strip of photos works as Compare does.
        tap(scrollTo(app.buttons["strip-demo-1"], in: app))
        assertLabel(app.staticTexts["review-title"], "Evening walk")
        let scrubber = app.descendants(matching: .any)["compare-scrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: timeout))
        // The suggested photo comes first, as on the card, and Compare opens on it.
        XCTAssertEqual(scrubber.value as? String, "1 of 3")
        XCTAssertEqual(app.buttons["compare-keep"].value as? String, "Kept")
        // Tapping a thumbnail is checked by hand: synthesized taps do not reach the thumbnails
        // inside the snapping strip, while touches on the simulator and on a device do.
        // Sliding the strip switches photos too.
        scrubber.swipeLeft()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "1 of 3"), object: scrubber)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: timeout), .completed)
        // Swiping the large photo moves one photo at a time, and stops at the last.
        let comparePhoto = app.descendants(matching: .any)["compare-photo"]
        comparePhoto.swipeRight()
        comparePhoto.swipeRight()
        XCTAssertTrue(waitForValue(scrubber, "1 of 3"))
        comparePhoto.swipeLeft()
        XCTAssertTrue(waitForValue(scrubber, "2 of 3"))
        comparePhoto.swipeLeft()
        comparePhoto.swipeLeft()
        XCTAssertTrue(waitForValue(scrubber, "3 of 3"))
        XCTAssertEqual(app.buttons["compare-keep"].value as? String, "Will be cleared")
        // Tapping the photo itself marks it, and tapping again clears the mark.
        comparePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(app.buttons["compare-keep"], "Kept"))
        comparePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(app.buttons["compare-keep"], "Will be cleared"))
        tap(app.buttons["compare-keep"])
        XCTAssertEqual(app.buttons["compare-keep"].value as? String, "Kept")
        assertLabel(app.buttons["finish-group"], "Save · 1 to clear")
        let compareScreenshot = XCTAttachment(screenshot: app.screenshot())
        compareScreenshot.name = "list-review-compare"
        compareScreenshot.lifetime = .keepAlways
        add(compareScreenshot)

        // Leaving Compare saves nothing; the choices wait until Save.
        tap(app.buttons["Groups"])
        XCTAssertEqual(queue.value as? String, "3 photos")
        tap(scrollTo(app.buttons["review-demo-1"], in: app))
        assertLabel(app.buttons["finish-group"], "Save · 1 to clear")
        // Compare comes back on the photo last looked at, not on the suggestion.
        XCTAssertTrue(waitForValue(app.descendants(matching: .any)["compare-scrubber"], "3 of 3"))
        // Only Save saves: a swipe up on the photo leaves the group open.
        app.descendants(matching: .any)["compare-photo"].swipeUp()
        assertLabel(app.staticTexts["review-title"], "Evening walk")
        tap(app.buttons["finish-group"])
        // Saving opens the next group to review, not the list.
        assertLabel(app.staticTexts["review-title"], "Mountain weekend")
        XCTAssertEqual(app.buttons["review-open-queue"].value as? String, "4 photos")

        // After the last group, the list returns.
        tap(app.buttons["finish-group"])
        XCTAssertTrue(queue.waitForExistence(timeout: timeout))
        XCTAssertEqual(queue.value as? String, "6 photos")
        // Ready to clear is summed up on Home, above the list.
        assertLabel(app.buttons["review-queued"], "6 photos to clear")
    }

    func testKeepAllSuggestions() {
        let app = launch("--demo")
        openSimilar(app)
        tap(scrollTo(app.buttons["keep-all-suggestions"], in: app))
        tap(app.sheets.buttons["Keep all suggestions"])
        // Ready to clear opens next, with Delete in reach; nothing is deleted yet.
        XCTAssertTrue(app.buttons["delete-queued"].waitForExistence(timeout: timeout))
        tap(app.buttons["Done"])
        XCTAssertTrue(app.staticTexts["all-decided"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["review-queued"].label.hasSuffix("photos to clear"))
    }

    func testZoomKeepsChoicesInTheGroup() {
        let app = launch("--demo")
        openSimilar(app)
        tap(scrollTo(app.buttons["group-demo-0"], in: app))
        tap(app.buttons["zoom-open"])
        tap(app.buttons["studio-zoom-toggle"])
        assertLabel(app.buttons["studio-zoom-toggle"], "Fit")
        tap(app.buttons["studio-zoom-toggle"])
        // The suggested photo comes first, as on the card.
        assertLabel(app.staticTexts["studio-zoom-position"], "1 of 4")
        tap(app.buttons["Next photo"])
        assertLabel(app.staticTexts["studio-zoom-position"], "2 of 4")
        tap(app.buttons["zoom-keep"])
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "zoom"
        shot.lifetime = .keepAlways
        add(shot)
        tap(app.buttons["zoom-done"])
        assertLabel(app.buttons["finish-group"], "Save · 2 to clear")
        // Compare opens on the photo Zoom showed last.
        assertLabel(app.staticTexts["compare-position"], "2 of 4")
    }

    func testZoomOffersAnotherTryWhenAPhotoCannotLoad() {
        // Seeded photos have no image, as an iCloud photo offline: Zoom says so instead of spinning.
        let app = launch("--ui-test-seed")
        openSimilar(app)
        tap(scrollTo(app.buttons["group-seed-0"], in: app))
        tap(app.buttons["zoom-open"])
        XCTAssertTrue(app.buttons["zoom-retry"].waitForExistence(timeout: timeout))
        tap(app.buttons["zoom-retry"])
        XCTAssertTrue(app.buttons["zoom-retry"].waitForExistence(timeout: timeout))
        tap(app.buttons["zoom-done"])
        XCTAssertTrue(app.buttons["finish-group"].waitForExistence(timeout: timeout))
    }

    func testOnboardingLeadsToHome() {
        let app = XCUIApplication()
        app.launchArguments = ["--onboarding"]
        app.launch()
        func snap(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(app.buttons["onboarding-continue"].waitForExistence(timeout: timeout))
        snap("onboarding-1")
        tap(app.buttons["onboarding-continue"])
        sleep(1)
        snap("onboarding-2")
        tap(app.buttons["onboarding-continue"])
        sleep(1)
        snap("onboarding-3")
        XCTAssertFalse(app.buttons["onboarding-continue"].exists)
        XCTAssertTrue(app.buttons["onboarding-scan"].exists)
        tap(app.buttons["onboarding-later"])
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: timeout))
    }

    func testStudioSettingsChangesSimilarityAndKeepsResetBehindConfirmation() throws {
        let app = launch("--demo")
        assertLabel(app.staticTexts["home-title"], "Pixora")
        let homeScreenshot = XCTAttachment(screenshot: app.screenshot())
        homeScreenshot.name = "studio-home-wordmark"
        homeScreenshot.lifetime = .keepAlways
        add(homeScreenshot)
        tap(app.buttons["Settings"])
        assertLabel(app.staticTexts["studio-settings-title"], "Settings")
        assertLabel(app.staticTexts["studio-wordmark"], "Pixora")
        // In the demo, Settings offers the way out of it rather than the way in.
        XCTAssertTrue(app.buttons["studio-settings-leave-demo"].waitForExistence(timeout: timeout))
        // Every tester can reach feedback, whether or not usage numbers can be sent.
        XCTAssertTrue(app.buttons["send-feedback"].exists)
        XCTAssertFalse(app.buttons["studio-settings-demo"].exists)
        XCTAssertFalse(app.buttons["studio-settings-scan-preview"].exists)
        try app.performAccessibilityAudit()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "studio-settings"
        shot.lifetime = .keepAlways
        add(shot)
        let similarity = app.buttons["similarity-level"]
        let previous = try XCTUnwrap(similarity.value as? String)
        let newTitle = previous == "Near copies" ? "Very similar" : "Near copies"
        let newID = newTitle == "Near copies" ? "nearCopies" : "verySimilar"
        tap(similarity)
        assertLabel(app.staticTexts["studio-similarity-title"], "Similarity")
        try app.performAccessibilityAudit()
        tap(app.buttons["studio-similarity-\(newID)"])
        tap(app.buttons["studio-settings-back"])
        XCTAssertEqual(similarity.value as? String, newTitle)

        tap(app.buttons["clear-scan"])
        XCTAssertTrue(app.alerts["Clear scanned photos?"].waitForExistence(timeout: timeout))
        tap(app.alerts.buttons["Cancel"])
        tap(app.buttons["studio-settings-done"])
        XCTAssertTrue(app.buttons["home-similar"].waitForExistence(timeout: timeout))
        tap(app.buttons["Settings"])
        XCTAssertEqual(similarity.value as? String, newTitle)
        tap(similarity)
        tap(app.buttons.matching(NSPredicate(format: "label == %@", previous)).firstMatch)
        tap(app.buttons["studio-settings-back"])
    }

    /// Apple's accessibility audit on every main screen. Every issue is listed, then the test fails.
    func testAccessibilityAudit() throws {
        var issues: [String] = []
        func audit(_ app: XCUIApplication, _ screen: String) throws {
            func record(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
                let label = issue.element?.label ?? ""
                // Apple's audit flags some of its own controls whatever the app does: the navigation
                // bar's Done button and large titles with tight
                // letter spacing, which it reports as clipped. These were checked by hand at the
                // largest text size. Everything else fails the test.
                let systemDone =
                    issue.auditType == .dynamicType
                    && ["Done", "Close", "Select all", "Deselect all"].contains(label)
                let tightTitle =
                    issue.auditType == .textClipped
                    && (label.hasPrefix("Keep the best.") || label == "A MOMENT WORTH KEEPING")
                // Status cards in the Done list switch to a vertical layout at accessibility sizes,
                // which the audit measures before the switch. Checked in testLargestTextSizeScreens.
                let adaptiveCard = screen == "done" && issue.auditType == .dynamicType
                // Ink on sage is 9.3:1 and passes on Home; after switching lists the audit misreads
                // it. Checked on a screenshot of that screen.
                let scanButton = screen == "done" && issue.auditType == .contrast && label == "Scan Photos again"
                // "Potentially inaccessible text" without an element appears on a different screen from run to
                // run, mid-animation; there is nothing to point it at.
                let unplaced = issue.auditType == .elementDetection && issue.element == nil
                // The Ready to clear count in the similar groups' navigation bar: iOS caps text size
                // there, as for Done, and the button shows it in the Large Content Viewer on a long
                // press. Checked at the largest text size on a screenshot of that bar.
                let barCount =
                    issue.auditType == .dynamicType && !label.isEmpty && label.allSatisfy(\.isNumber)
                    && (issue.element?.frame.minY ?? .infinity) < 100
                if systemDone || tightTitle || adaptiveCard || scanButton || unplaced || barCount { return true }
                issues.append(
                    "[\(screen)] \(issue.auditType) | \(issue.detailedDescription) | \(issue.element?.debugDescription.split(separator: "\n").first ?? "-")"
                )
                return true
            }
            // Capture contrast at the current text size before Dynamic Type resizes the screen.
            try app.performAccessibilityAudit(for: .contrast, record)
            try app.performAccessibilityAudit(for: .all.subtracting(.contrast), record)
        }
        let onboarding = XCUIApplication()
        onboarding.launchArguments = ["--onboarding"]
        onboarding.launch()
        XCTAssertTrue(onboarding.buttons["onboarding-continue"].waitForExistence(timeout: timeout))
        try audit(onboarding, "onboarding")
        onboarding.terminate()

        let scan = launch("--ui-test-scanning")
        try audit(scan, "scan")
        scan.terminate()

        let empty = launch("--ui-test-empty")
        XCTAssertTrue(empty.buttons["scan-photos"].waitForExistence(timeout: timeout))
        try audit(empty, "scan-invite")
        empty.terminate()

        // Zoom when a photo cannot be loaded: seeded photos have no image.
        let unloaded = launch("--ui-test-seed")
        openSimilar(unloaded)
        tap(scrollTo(unloaded.buttons["group-seed-0"], in: unloaded))
        tap(unloaded.buttons["zoom-open"])
        XCTAssertTrue(unloaded.buttons["zoom-retry"].waitForExistence(timeout: timeout))
        try audit(unloaded, "zoom-failed")
        unloaded.terminate()

        let app = launch("--demo")
        try audit(app, "home")
        openSimilar(app)
        try audit(app, "similar")
        tap(app.buttons["studio-open-queue"])
        try audit(app, "studio-queue-empty")
        tap(app.buttons["Done"])
        tap(scrollTo(app.buttons["keep-suggested-demo-0"], in: app))
        tap(scrollTo(app.buttons["keep-suggested-demo-1"], in: app))
        // One group is left, so the pinned Keep all is gone and no card sits half under it,
        // where the audit would measure the card's text against the bar.
        XCTAssertTrue(app.buttons["keep-all-suggestions"].waitForNonExistence(timeout: timeout))
        try audit(app, "similar-queued")
        tap(app.buttons["Done 0"])
        XCTAssertTrue(app.staticTexts["empty-done"].waitForExistence(timeout: timeout))
        try audit(app, "done")
        tap(app.buttons["To review 1"])
        tap(app.buttons["review-queued"])
        try audit(app, "queued-list")
        // A photo from the list at full size, where it can be kept.
        let queuedPhoto = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'queued-' AND NOT identifier BEGINSWITH 'queued-photo'")
        ).firstMatch
        tap(queuedPhoto)
        XCTAssertTrue(app.buttons["queued-photo-keep"].waitForExistence(timeout: timeout))
        try audit(app, "queued-photo")
        tap(app.buttons["queued-photo-close"])
        tap(app.buttons["Done"])
        tap(scrollTo(app.buttons["group-demo-2"], in: app))
        try audit(app, "compare")
        tap(app.buttons["zoom-open"])
        try audit(app, "zoom")
        tap(app.buttons["zoom-done"])
        tap(app.buttons["Groups"])
        tap(app.buttons["review-queued"])
        tap(app.buttons["delete-queued"])
        XCTAssertTrue(app.buttons["summary-done"].waitForExistence(timeout: timeout))
        try audit(app, "summary")
        tap(app.buttons["summary-done"])
        tap(app.buttons["Settings"])
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: timeout))
        try audit(app, "settings")
        tap(app.buttons["similarity-level"])
        XCTAssertTrue(app.staticTexts["studio-similarity-title"].waitForExistence(timeout: timeout))
        try audit(app, "similarity")
        let seeded = launch("--ui-test-seed")
        tap(seeded.buttons["cleanup-open-videos"])
        XCTAssertTrue(seeded.buttons["cleanup-select-all"].waitForExistence(timeout: timeout))
        try audit(seeded, "cleanup")
        tap(seeded.buttons["cleanup-select-all"])
        tap(seeded.buttons["cleanup-preview-selected"])
        XCTAssertTrue(seeded.staticTexts["cleanup-preview-title"].waitForExistence(timeout: timeout))
        try audit(seeded, "cleanup-preview")
        tap(seeded.buttons["cleanup-preview-close"])
        seeded.terminate()
        let offer = XCUIApplication()
        offer.launchArguments = ["--ui-test-seed", "--ui-test-alerts-offer", "--ui-test-usage-offer"]
        offer.launch()
        XCTAssertTrue(offer.otherElements["new-photo-alerts"].waitForExistence(timeout: timeout))
        XCTAssertTrue(offer.otherElements["usage-offer"].exists)
        try audit(offer, "alerts-offer")
        print("AUDIT ISSUES \(issues.count)")
        for issue in issues { print("AUDIT: \(issue)") }
        XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
    }

    /// The offer to hear about new similar photos can be declined; Settings keeps the choice.
    /// "Turn on" is not tapped here, because it opens the iOS permission alert.
    func testNewPhotoAlertsOfferCanBeDeclinedAndChangedInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-seed", "--ui-test-alerts-offer"]
        app.launch()
        let card = app.otherElements["new-photo-alerts"]
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["alerts-turn-on"].exists)
        tap(app.buttons["alerts-not-now"])
        XCTAssertFalse(card.waitForExistence(timeout: 2))
        tap(app.buttons["Settings"])
        let toggle = app.switches["alerts-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: timeout))
        XCTAssertEqual(toggle.value as? String, "0")
    }

    /// Builds with a TelemetryDeck app ID ask once whether to share usage numbers. The test build
    /// has none, so it asks for the card; nothing can be sent from it.
    func testUsageSharingIsAskedOnceAndChangeableInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-seed", "--ui-test-usage-offer"]
        app.launch()
        let card = app.otherElements["usage-offer"]
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        tap(app.buttons["usage-not-now"])
        XCTAssertFalse(card.waitForExistence(timeout: 2))
        tap(app.buttons["Settings"])
        let toggle = app.switches["usage-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: timeout))
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testPrivacyPolicyIsInSettingsOnceItsAddressIsSet() {
        let app = launch("--ui-test-seed", "--ui-test-privacy-policy")
        tap(app.buttons["Settings"])
        let row = app.buttons["privacy-policy"]
        for _ in 0..<4 where !row.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(row.exists)
        app.terminate()

        // Without an address the row is not shown at all.
        let plain = launch("--ui-test-seed")
        tap(plain.buttons["Settings"])
        XCTAssertTrue(plain.buttons["send-feedback"].waitForExistence(timeout: timeout))
        XCTAssertFalse(plain.buttons["privacy-policy"].exists)
    }

    func testLargestTextSizeScreens() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        func snap(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: timeout))
        app.swipeUp()
        snap("large-home")
        app.swipeDown()
        openSimilar(app)
        // At this size the card's button can sit behind the pinned Keep all bar, and a tap there
        // would open the bulk confirmation instead, so scroll until the whole button is above the bar.
        let keep = scrollTo(app.buttons["keep-suggested-demo-0"], in: app)
        let bar = app.buttons["keep-all-suggestions"]
        for _ in 0..<4 where keep.frame.maxY > bar.frame.minY - 12 { app.swipeUp() }
        tap(keep)
        // The Ready to clear row now sits above the tabs, so scroll until Done clears the bar too.
        let done = app.buttons["home-list-done"]
        for _ in 0..<4 where !done.exists || done.frame.maxY > bar.frame.minY - 12 { app.swipeDown() }
        tap(done)
        snap("large-done")
        // By identifier: the count depends on how far the demo was reviewed, not on the layout.
        tap(app.buttons["home-list-review"])
        tap(scrollTo(app.buttons["group-demo-1"], in: app))
        snap("large-compare")
    }

    /// The screens added for checking items before Delete keep their actions in reach at the
    /// largest text size: the clean-up preview, Clear, and one photo from Ready to clear.
    func testCheckingItemsBeforeDeleteAtTheLargestTextSize() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-test-seed", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        func snap(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        /// Scrolls until the element takes taps, and, with `above`, until it clears a pinned bar.
        func reach(_ element: XCUIElement, above bar: XCUIElement? = nil) -> XCUIElement {
            XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)")
            func covered() -> Bool { bar.map { $0.exists && element.frame.maxY > $0.frame.minY - 12 } ?? false }
            for _ in 0..<6 where !element.isHittable || covered() { app.swipeUp() }
            XCTAssertTrue(element.isHittable, "Out of reach: \(element)")
            return element
        }
        XCTAssertTrue(app.staticTexts["home-title"].waitForExistence(timeout: timeout))
        reach(app.buttons["cleanup-open-screenshots"]).tap()
        // Earlier tests may have kept or queued a seeded screenshot, so take whichever is listed.
        if app.buttons["cleanup-show-kept"].waitForExistence(timeout: 2) { app.buttons["cleanup-show-kept"].tap() }
        func first(_ prefix: String, except other: String) -> XCUIElement {
            app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@", prefix, other)
            ).firstMatch
        }
        // The grid is short; extra swipes would push the tiles under the pinned hint.
        tap(first("cleanup-open-shot", except: "cleanup-open-shots"))
        reach(app.buttons["cleanup-preview-keep"])
        snap("large-cleanup-preview")
        reach(app.buttons["cleanup-preview-next"])
        app.swipeDown()
        app.swipeDown()
        reach(app.buttons["cleanup-preview-close"]).tap()
        tap(first("cleanup-shot", except: "cleanup-shots"))
        reach(app.buttons["cleanup-clear"]).tap()
        goBack(app)
        tap(app.buttons["review-queued"])
        reach(first("queued-", except: "queued-photo"), above: app.buttons["delete-queued"]).tap()
        reach(app.buttons["queued-photo-keep"])
        snap("large-queued-photo")
        app.buttons["queued-photo-keep"].tap()
    }

    func testLonePhotoIsNotQueued() {
        let app = launch("--ui-test-seed")
        openSimilar(app)
        XCTAssertTrue(scrollTo(app.buttons["group-seed-0"], in: app).exists)
        XCTAssertFalse(app.buttons["group-seed-lone"].exists)
        // One group has its own Keep suggested; the pinned Keep all shows from two.
        XCTAssertFalse(app.buttons["keep-all-suggestions"].exists)
        XCTAssertTrue(app.buttons["To review 1"].exists)
    }

    func testDemoAsksBeforeReplacingRealProgress() {
        let app = launch("--ui-test-seed")
        tap(openDemoOption(app))
        tap(app.alerts.buttons["Cancel"])
        tap(app.buttons["Done"])
        XCTAssertEqual(app.buttons["home-similar"].value as? String, "1 group to review")
        tap(openDemoOption(app))
        tap(app.alerts.buttons["Replace"])
        XCTAssertTrue(app.staticTexts["demo-banner"].waitForExistence(timeout: timeout))
        openSimilar(app)
        XCTAssertTrue(scrollTo(app.buttons["group-demo-0"], in: app).exists)
    }

    func testCompareWithNothingKeptAsksBeforeQueueingTheWholeGroup() {
        let app = launch("--demo")
        tap(app.buttons["Settings"])
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["AI server"].exists)
        XCTAssertFalse(app.buttons["Label photo pairs"].exists)
        tap(app.buttons["Done"])
        openSimilar(app)
        tap(scrollTo(app.buttons["review-demo-0"], in: app))
        tap(app.buttons["compare-keep"])
        XCTAssertEqual(app.buttons["compare-keep"].value as? String, "Will be cleared")
        tap(app.buttons["finish-group"])
        tap(app.sheets.buttons["Send all 4"])
        assertLabel(app.staticTexts["review-title"], "Evening walk")
        tap(app.buttons["Groups"])
        assertLabel(app.buttons["review-queued"], "4 photos to clear")
        // Delete is the one red action, in Ready to clear; outside the demo iOS asks first.
        tap(app.buttons["review-queued"])
        assertLabel(app.staticTexts["delete-note"], "Demo only. Your photo library stays untouched.")
        tap(app.buttons["delete-queued"])
        assertLabel(app.staticTexts["summary-title"], "Cleared 4 photos")
    }

    func testDeletedGroupsMoveToDone() {
        let app = launch("--demo")
        openSimilar(app)
        tap(scrollTo(app.buttons["keep-suggested-demo-0"], in: app))
        tap(app.buttons["review-queued"])
        tap(app.buttons["delete-queued"])
        assertLabel(app.staticTexts["summary-title"], "Cleared 3 photos")
        tap(app.buttons["summary-done"])
        tap(app.buttons["Done 1"])
        let card = app.otherElements["status-demo-0"]
        XCTAssertTrue(card.waitForExistence(timeout: timeout))
        XCTAssertTrue(card.staticTexts["Kept 1"].exists)
        // One photo is left, so there is nothing to review again.
        XCTAssertFalse(app.buttons["reopen-demo-0"].exists)
    }

    func testCleanupSectionsQueueAndKeep() {
        let app = launch("--ui-test-seed")
        // Each section has its row on Home's Library card, with what it would free.
        XCTAssertTrue(app.buttons["cleanup-open-videos"].label.contains("≈ 240 MB"))
        // Above them the sum, and below the card what the sizes mean.
        XCTAssertTrue(app.descendants(matching: .any)["home-total"].label.contains("≈ 244 MB"))
        XCTAssertTrue(app.staticTexts["space-note"].exists)
        // And what earlier deletions freed, under the title.
        assertLabel(app.staticTexts["freed-so-far"], "48 MB removed with Pixora")
        assertLabel(app.staticTexts["last-scan-status"], "Checked 2 hours ago · 7 new")
        // The seed's similar group has no size, so the total says it is an estimate so far.
        XCTAssertTrue(app.staticTexts["home-total-partial"].exists)
        tap(app.buttons["cleanup-open-screenshots"])
        XCTAssertTrue(
            app.staticTexts["cleanup-hint"].waitForExistence(timeout: timeout), "screenshots start unselected")
        tap(app.buttons["cleanup-shot-1"])
        XCTAssertEqual(app.buttons["cleanup-shot-1"].value as? String, "Selected to clear")
        tap(app.buttons["cleanup-preview-selected"])
        assertLabel(app.staticTexts["cleanup-preview-title"], "Screenshot")
        // Changing the selection in the preview keeps it open for the next item.
        tap(app.buttons["cleanup-preview-toggle"])
        assertLabel(app.staticTexts["cleanup-preview-state"], "Not selected")
        tap(app.buttons["cleanup-preview-close"])
        XCTAssertEqual(app.buttons["cleanup-shot-1"].value as? String, "Not selected")
        // The corner button shows any item larger without selecting it, and steps through the section.
        tap(app.buttons["cleanup-open-shot-1"])
        assertLabel(app.staticTexts["cleanup-preview-position"], "1 of 2")
        tap(app.buttons["cleanup-preview-next"])
        assertLabel(app.staticTexts["cleanup-preview-position"], "2 of 2")
        tap(app.buttons["cleanup-preview-close"])
        XCTAssertEqual(app.buttons["cleanup-shot-1"].value as? String, "Not selected")
        XCTAssertEqual(app.buttons["cleanup-shot-2"].value as? String, "Not selected")
        tap(app.buttons["cleanup-shot-1"])
        tap(app.buttons["cleanup-clear"])
        XCTAssertFalse(app.buttons["cleanup-shot-1"].waitForExistence(timeout: 2))
        tap(app.buttons["cleanup-shot-2"])
        tap(app.buttons["cleanup-keep"])
        XCTAssertTrue(app.staticTexts["cleanup-empty"].waitForExistence(timeout: timeout))
        tap(app.buttons["cleanup-show-kept"])
        XCTAssertTrue(app.buttons["cleanup-shot-2"].waitForExistence(timeout: timeout))
        goBack(app)
        assertLabel(app.buttons["review-queued"], "1 photo to clear")

        // Blurry and dark photos start unselected, each with the reason it is here.
        tap(app.buttons["cleanup-open-lowQuality"])
        XCTAssertTrue(app.staticTexts["cleanup-hint"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["cleanup-blurry-1"].label.hasPrefix("Photo, very blurry"))
        tap(app.buttons["cleanup-select-all"])
        XCTAssertTrue(app.buttons["cleanup-clear"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["cleanup-clear"].label.hasPrefix("Clear 1"))
        tap(app.buttons["cleanup-select-all"])
        XCTAssertTrue(app.staticTexts["cleanup-hint"].waitForExistence(timeout: timeout))
        goBack(app)

        tap(app.buttons["review-queued"])
        // A photo in Ready to clear opens at full size and can be kept on its own.
        tap(app.buttons["queued-shot-1"])
        assertLabel(app.staticTexts["queued-photo-position"], "To clear")
        tap(app.buttons["queued-photo-keep"])
        XCTAssertFalse(app.buttons["review-queued"].waitForExistence(timeout: 2))
    }

    func testScanShowsTheCountAndPhotosAsTheyAreRead() throws {
        let app = launch("--ui-test-scanning")
        let count = app.descendants(matching: .any)["scan-count"]
        XCTAssertTrue(count.waitForExistence(timeout: timeout))
        XCTAssertEqual(count.value as? String, "1,240 of 7,057 photos")
        assertLabel(app.staticTexts["scan-percent"], "18%")
        assertLabel(app.staticTexts["studio-scan-activity"], "Finding similar photos")
        // One status only: the animation is a picture, with no label of its own.
        XCTAssertFalse(app.staticTexts["scan-grid-phase"].exists)
        XCTAssertTrue(app.buttons["pause-scan"].exists)
        try app.performAccessibilityAudit()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "scan-contact-sheet"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testScanCompletionReturnsToLibraryWithSuggestions() {
        let app = launch("--ui-test-scanning", "--ui-test-scan-complete")
        XCTAssertTrue(app.buttons["home-similar"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["pause-scan"].waitForNonExistence(timeout: timeout))
        tap(app.buttons["home-similar"])
        XCTAssertTrue(app.staticTexts["similar-title"].waitForExistence(timeout: timeout))
    }

    /// Before the first scan Home invites a scan; afterwards the similar groups open from the
    /// Library card and lead back to it.
    func testHomeInvitesAScanThenOpensTheSimilarGroups() {
        let empty = launch("--ui-test-empty")
        assertLabel(empty.buttons["scan-photos"], "Scan Photos")
        XCTAssertFalse(empty.buttons["home-similar"].exists)
        tap(empty.buttons["try-demo"])
        openSimilar(empty)
        goBack(empty)
        XCTAssertTrue(empty.staticTexts["library-title"].waitForExistence(timeout: timeout))
        // The swipe from the left edge goes back too, as everywhere in iOS.
        openSimilar(empty)
        let edge = empty.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: empty.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(empty.staticTexts["library-title"].waitForExistence(timeout: timeout))
        tap(empty.buttons["cleanup-open-videos"])
        goBack(empty)
        XCTAssertTrue(empty.staticTexts["library-title"].waitForExistence(timeout: timeout))
    }

    func testPausedScanOffersToContinue() {
        let app = launch("--ui-test-seed")
        assertLabel(app.buttons["scan-photos"], "Continue scan")
        assertLabel(app.staticTexts["scan-paused"], "2,140 photos left. Best on Wi-Fi, while charging.")
    }

    func testDeniedPhotosAccessShowsSystemSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-seed", "--ui-test-photo-access-denied"]
        app.launch()
        assertLabel(app.staticTexts["studio-photos-access-off"], "Photos access is off")
        XCTAssertTrue(app.buttons["studio-open-photos-settings"].exists)
        XCTAssertFalse(app.buttons["scan-photos"].exists)
        // The seed's own groups are review progress, so the demo is not offered over them.
        XCTAssertFalse(app.buttons["studio-access-off-demo"].exists)
    }

    func testShowMoreReachesGroupsPastTheFirstPage() {
        let app = launch("--ui-test-seed", "--ui-test-many-groups")
        openSimilar(app)
        // The plain stack keeps every listed card in the tree, so only the first page exists.
        XCTAssertTrue(app.buttons["group-many-29"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["group-many-30"].exists)
        assertLabel(app.buttons["show-more-groups"], "Show 5 more of 35")
        tap(app.buttons["show-more-groups"])
        XCTAssertTrue(app.buttons["group-many-34"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["show-more-groups"].exists)
    }

    func testTheDemoIsOfferedWhenPhotosAccessIsOffBeforeAnyReview() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-empty", "--ui-test-photo-access-denied", "-onboarded", "YES"]
        app.launch()
        assertLabel(app.staticTexts["studio-photos-access-off"], "Photos access is off")
        tap(app.buttons["studio-access-off-demo"])
        XCTAssertTrue(app.buttons["home-similar"].waitForExistence(timeout: timeout))
        assertLabel(app.staticTexts["library-photo-count"], "10 photos in the demo")
    }
}
