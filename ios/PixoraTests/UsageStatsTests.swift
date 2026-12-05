import XCTest

@testable import Pixora

@MainActor final class UsageStatsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        super.setUp()
        suite = "usage-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testOneSignalADayEvenWithNothingToReport() {
        XCTAssertEqual(
            UsageStats.due(scans: 0, deleted: 0, lastSentDay: nil, today: "2026-12-05"),
            UsageStats.Summary(scans: 0, photosDeleted: 0))
        XCTAssertNil(UsageStats.due(scans: 0, deleted: 0, lastSentDay: "2026-12-05", today: "2026-12-05"))
    }

    func testActivityIsSentTheSameDaySoNothingWaitsForAReturn() {
        XCTAssertEqual(
            UsageStats.due(scans: 1, deleted: 40, lastSentDay: "2026-12-05", today: "2026-12-05"),
            UsageStats.Summary(scans: 1, photosDeleted: 40))
    }

    func testOnlyNumbersAreSent() {
        let parameters = UsageStats.parameters(UsageStats.Summary(scans: 2, photosDeleted: 140))
        XCTAssertEqual(parameters, ["scans": "2", "photosDeleted": "140"])
    }

    func testCountersAddUpAndResetOnceTaken() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.deleted(30, defaults: defaults)
        UsageStats.deleted(12, defaults: defaults)
        XCTAssertEqual(
            UsageStats.takeSummary(now: now, defaults: defaults), UsageStats.Summary(scans: 1, photosDeleted: 42))
        XCTAssertNil(UsageStats.takeSummary(now: now, defaults: defaults), "Already sent today, nothing new")
        XCTAssertNotNil(UsageStats.takeSummary(now: now, force: true, defaults: defaults), "Saying yes sends at once")
        XCTAssertNotNil(UsageStats.takeSummary(now: now.addingTimeInterval(86_400), defaults: defaults))
    }

    func testNothingIsCountedAfterTheAnswerIsNo() {
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.setSharing(false, defaults: defaults)
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.deleted(10, defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: UsageStats.scansKey), 0)
        XCTAssertEqual(defaults.integer(forKey: UsageStats.deletedKey), 0)
        XCTAssertTrue(defaults.bool(forKey: UsageStats.answeredKey))
    }

    func testOnlyARealAppIDTurnsSharingOn() {
        XCTAssertFalse(UsageStats.isAppID(""), "An unset build setting")
        XCTAssertFalse(UsageStats.isAppID("$(TELEMETRYDECK_APP_ID)"))
        XCTAssertTrue(UsageStats.isAppID("C7F06094-526E-41A8-993F-906AD7079A62"))
    }
}
