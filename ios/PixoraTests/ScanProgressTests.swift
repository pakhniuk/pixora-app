import XCTest

@testable import Pixora

final class ScanProgressTests: XCTestCase {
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
