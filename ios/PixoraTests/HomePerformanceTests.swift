import XCTest

@testable import Pixora

/// Home reads the summary and the review list many times while it draws. On a library of
/// thousands of photos each read must be cheap, or every screen change waits for it.
@MainActor final class HomePerformanceTests: XCTestCase {
    private func largeStore() throws -> LibraryStore {
        let store = LibraryStore(directory: try makeTemporaryDirectory())
        let shots = (0..<9_000).map { makeShot("p\($0)") }
        store.scanned = shots
        store.groups = (0..<1_200).map { index in
            makeGroup("g\(index)", ["p\(index * 3)", "p\(index * 3 + 1)", "p\(index * 3 + 2)"])
        }
        return store
    }

    func testHomeReadsStayFastOnALargeLibrary() throws {
        let store = try largeStore()
        let start = Date()
        // About what Home and the Similar screen read in a few redraws.
        for _ in 0..<50 {
            _ = store.summary
            _ = store.pendingGroups.prefix(30)
            _ = store.queuedGroups
            _ = store.doneGroups.count
        }
        // Without the cache this took about 1.9 s on a Mac simulator; with it, a few hundredths.
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }

    /// The cache must never show an old list: every change to the state it comes from clears it.
    func testCachedListsFollowEveryChange() throws {
        let store = try largeStore()
        XCTAssertEqual(store.pendingGroups.count, 1_200)
        XCTAssertEqual(store.summary.groupsToReview, 1_200)
        store.groups[0].queuedAt = Date()
        XCTAssertEqual(store.pendingGroups.count, 1_199)
        XCTAssertEqual(store.queuedGroups.map(\.id), ["g0"])
        XCTAssertEqual(store.summary.groupsToReview, 1_199)
        store.cleared = ClearedTotals(photos: 1, bytes: 10)
        XCTAssertEqual(store.summary.freedBytes, 10)
        store.scanned.removeAll()
        XCTAssertEqual(store.summary.photos, 0)
    }

    func testTimingMarksPassTheWorkThrough() async {
        Timing.mark("Test mark")
        let value = await Timing.measure("Test span") { 42 }
        XCTAssertEqual(value, 42)
    }
}
