import XCTest

@testable import Pixora

final class ScanProgressTests: XCTestCase {
    func testMainScanAnimationMovesFromScanningToGroupingToSelectedShots() {
        XCTAssertEqual(ScanTileGrid.phase(elapsed: 0.5), .scanning)
        XCTAssertEqual(ScanTileGrid.phase(elapsed: 1.2), .grouping)
        XCTAssertEqual(ScanTileGrid.phase(elapsed: 1.6), .suggested)
        XCTAssertEqual(ScanTileGrid.phase(elapsed: 30), .suggested)
    }

    func testFastScanWaitsOnlyForTheRemainingAnimationTime() {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        XCTAssertEqual(
            ScanTileGrid.remaining(at: start.addingTimeInterval(1), since: start).components.seconds, 2)
        // In the hold or the fade of a round, the checked tiles are on screen: no wait.
        XCTAssertEqual(ScanTileGrid.remaining(at: start.addingTimeInterval(3.5), since: start), .zero)
        XCTAssertEqual(ScanTileGrid.remaining(at: start.addingTimeInterval(4.2), since: start), .zero)
        // A later round that has just started plays to its checked tiles.
        XCTAssertEqual(
            ScanTileGrid.remaining(at: start.addingTimeInterval(4.4 + 1), since: start).components.seconds, 2)
    }

    func testScanAnimationRepeatsWithAFadeBetweenRounds() {
        let cycle = ScanTileGrid.cycleSeconds
        XCTAssertEqual(ScanTileGrid.loopTime(elapsed: cycle + 0.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(ScanTileGrid.phase(elapsed: ScanTileGrid.loopTime(elapsed: cycle * 3 + 0.5)), .scanning)
        // The first round starts at full strength; later rounds fade in.
        XCTAssertEqual(ScanTileGrid.opacity(elapsed: 0), 1)
        XCTAssertEqual(ScanTileGrid.opacity(elapsed: cycle), 0, accuracy: 0.001)
        XCTAssertEqual(ScanTileGrid.opacity(elapsed: 2), 1)
        // The end of a round fades out.
        XCTAssertLessThan(ScanTileGrid.opacity(elapsed: cycle - 0.1), 0.5)
    }

    func testProgressFractionIsClamped() {
        XCTAssertEqual(ScanProgress(done: 0, total: 0).fraction, 0)
        XCTAssertEqual(ScanProgress(done: 50, total: 200).fraction, 0.25)
        XCTAssertEqual(ScanProgress(done: 300, total: 200).fraction, 1)
    }

    func testShownCountMovesInRoundSteps() {
        XCTAssertEqual(ScanProgress(done: 237, total: 400).shown.done, 230)
        XCTAssertEqual(ScanProgress(done: 1_249, total: 7_057).shown.done, 1_240)
        // iCloud downloads are slow, so their count moves two at a time.
        XCTAssertEqual(ScanProgress(done: 6_703, total: 7_057, downloading: true).shown.done, 6_702)
        XCTAssertEqual(ScanProgress(done: 7_057, total: 7_057).shown.done, 7_057)
        XCTAssertEqual(ScanProgress(done: 5, total: 0).shown.done, 0)
    }

    func testProgressCoversTheWholeLibraryAndOnlyGrows() {
        // 7,000 photos, 3,000 of them read in an earlier scan: the count starts at 4,000.
        XCTAssertEqual(ScanProgress.library(photos: 7_000, toRead: 3_000, finished: 0, downloading: false).done, 4_000)
        XCTAssertEqual(
            ScanProgress.library(photos: 7_000, toRead: 3_000, finished: 2_600, downloading: false).done, 6_600)
        // The iCloud pass carries on from there instead of starting again at zero.
        let cloud = ScanProgress.library(photos: 7_000, toRead: 3_000, finished: 2_700, downloading: true)
        XCTAssertEqual(cloud.done, 6_700)
        XCTAssertEqual(cloud.total, 7_000)
        XCTAssertEqual(ScanProgress.library(photos: 10, toRead: 10, finished: 12, downloading: false).done, 10)
    }
}
