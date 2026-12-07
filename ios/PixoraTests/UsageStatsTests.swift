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
        XCTAssertEqual(
            parameters, ["scans": "2", "photosDeleted": "140", "groupsDecided": "0", "keepAll": "0"])
        let first = UsageStats.parameters(
            UsageStats.Summary(scans: 0, photosDeleted: 3, groupsDecided: 4, keepAll: 1, minutesToFirstDeletion: 12))
        XCTAssertEqual(first["minutesToFirstDeletion"], "12")
        XCTAssertEqual(first["groupsDecided"], "4")
    }

    /// The beta's exit criteria: how many people finish a group, and how soon they first delete.
    func testDecisionsAndTheTimeToTheFirstDeletionAreCountedOnce() {
        let scan = Date(timeIntervalSince1970: 1_796_000_000)
        UsageStats.scanFinished(now: scan, defaults: defaults)
        UsageStats.decided(1, defaults: defaults)
        UsageStats.decided(5, keepAll: true, defaults: defaults)
        UsageStats.decided(0, keepAll: true, defaults: defaults)
        UsageStats.deleted(8, now: scan.addingTimeInterval(25 * 60), defaults: defaults)
        let summary = UsageStats.takeSummary(now: scan, defaults: defaults)
        XCTAssertEqual(summary?.groupsDecided, 6)
        XCTAssertEqual(summary?.keepAll, 1, "an empty Keep all is not counted")
        XCTAssertEqual(summary?.minutesToFirstDeletion, 25)
        // A later scan and deletion never send the time again.
        UsageStats.scanFinished(now: scan.addingTimeInterval(3_600), defaults: defaults)
        UsageStats.deleted(2, now: scan.addingTimeInterval(7_200), defaults: defaults)
        XCTAssertNil(UsageStats.takeSummary(now: scan, force: true, defaults: defaults)?.minutesToFirstDeletion)
    }

    func testCountersAddUpAndResetOnceTaken() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.deleted(30, defaults: defaults)
        UsageStats.deleted(12, defaults: defaults)
        XCTAssertEqual(
            UsageStats.takeSummary(now: now, defaults: defaults),
            UsageStats.Summary(scans: 1, photosDeleted: 42, minutesToFirstDeletion: 0))
        XCTAssertNil(UsageStats.takeSummary(now: now, defaults: defaults), "Already sent today, nothing new")
        XCTAssertNotNil(UsageStats.takeSummary(now: now, force: true, defaults: defaults), "Saying yes sends at once")
        XCTAssertNotNil(UsageStats.takeSummary(now: now.addingTimeInterval(86_400), defaults: defaults))
    }

    func testNothingIsCountedAfterTheAnswerIsNo() {
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.setSharing(false, defaults: defaults)
        UsageStats.scanFinished(defaults: defaults)
        UsageStats.deleted(10, defaults: defaults)
        UsageStats.decided(3, keepAll: true, defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: UsageStats.decidedKey), 0)
        XCTAssertEqual(defaults.integer(forKey: UsageStats.scansKey), 0)
        XCTAssertEqual(defaults.integer(forKey: UsageStats.deletedKey), 0)
        XCTAssertTrue(defaults.bool(forKey: UsageStats.answeredKey))
    }

    func testOnlyARealAppIDTurnsSharingOn() {
        XCTAssertFalse(UsageStats.isAppID(""), "An unset build setting")
        XCTAssertFalse(UsageStats.isAppID("$(TELEMETRYDECK_APP_ID)"))
        XCTAssertTrue(UsageStats.isAppID("C7F06094-526E-41A8-993F-906AD7079A62"))
    }

    func testSayingNoDropsSignalsQueuedForLater() throws {
        let file = try XCTUnwrap(UsageStats.queueFile)
        try Data("[]".utf8).write(to: file)
        UsageStats.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testALaunchWithoutSharingDropsSignalsLeftFromBefore() throws {
        let file = try XCTUnwrap(UsageStats.queueFile)
        try Data("[]".utf8).write(to: file)
        // Tests run without an app ID, so sharing is off, as after a No.
        XCTAssertFalse(UsageStats.sharing)
        UsageStats.start()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testThePrivacyPolicyRowNeedsAFullHTTPSAddress() {
        XCTAssertEqual(PrivacyPolicy.parse(" https://pixora.example/privacy ")?.host, "pixora.example")
        XCTAssertNil(PrivacyPolicy.parse(nil))
        XCTAssertNil(PrivacyPolicy.parse(""))
        XCTAssertNil(PrivacyPolicy.parse("$(PRIVACY_POLICY_URL)"), "an unexpanded build setting")
        XCTAssertNil(PrivacyPolicy.parse("http://pixora.example/privacy"))
        XCTAssertNil(PrivacyPolicy.parse("pixora.example/privacy"))
    }
}
