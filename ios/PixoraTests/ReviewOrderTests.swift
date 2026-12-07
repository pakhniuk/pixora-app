import XCTest

@testable import Pixora

/// Home lists the groups with the most photos to clear first, and Compare moves through them in
/// the same order, so a few decisions free the most.
@MainActor
final class ReviewOrderTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testLargestGroupsComeFirstAndTiesKeepTheScanOrder() {
        let small = makeGroup("small", ["a", "b"])
        let big = makeGroup("big", ["c", "d", "e", "f"])
        let middleOld = makeGroup("middle-1", ["g", "h", "i"])
        let middleNew = makeGroup("middle-2", ["j", "k", "l"])
        let order = PhotoGroup.reviewOrder([small, middleOld, big, middleNew])
        XCTAssertEqual(order.map(\.id), ["big", "middle-1", "middle-2", "small"])
    }

    func testProgressCountsOnlyGroupsWorthADecision() {
        var decided = makeGroup("decided", ["a", "b"])
        decided.queuedAt = Date()
        let open = makeGroup("open", ["c", "d"])
        let lone = makeGroup("lone", ["e"])
        var favorites = makeGroup("favorites", ["f", "g"])
        for index in favorites.shots.indices { favorites.shots[index].favorite = true }
        var pick = makeGroup("cleanup-screenshots", ["h", "i"])
        pick.cleanup = .screenshots
        pick.queuedAt = Date()
        let progress = PhotoGroup.reviewProgress([decided, open, lone, favorites, pick])
        XCTAssertEqual(progress.decided, 1)
        XCTAssertEqual(progress.total, 2)
        // Nothing decided yet: the bar stays empty instead of starting half full.
        XCTAssertEqual(PhotoGroup.reviewProgress([open, lone]).decided, 0)
    }

    func testProtectedPhotosDoNotCountAndSizeBreaksTies() {
        var favorites = makeGroup("favorites", ["a", "b", "c", "d"])
        for index in 1...3 { favorites.shots[index].favorite = true }
        var light = makeGroup("light", ["e", "f"])
        light.shots[0].bytes = 1
        var heavy = makeGroup("heavy", ["g", "h"])
        heavy.shots[0].bytes = 900
        // Favorites has four photos but only one that can be cleared.
        let order = PhotoGroup.reviewOrder([favorites, light, heavy])
        XCTAssertEqual(order.map(\.id), ["heavy", "light", "favorites"])
    }

    func testHomeAndCompareFollowTheSameOrder() {
        let store = LibraryStore(directory: directory)
        store.groups = [
            makeGroup("small", ["a", "b"]), makeGroup("big", ["c", "d", "e", "f"]),
            makeGroup("middle", ["g", "h", "i"]),
        ]
        XCTAssertEqual(store.pendingGroups.map(\.id), ["big", "middle", "small"])
        // Saving the biggest group in Compare opens the next one down the list, not the next by date.
        store.currentID = "big"
        store.queue(groupID: "big", kept: ["c"])
        XCTAssertEqual(store.currentID, "middle")
        store.queue(groupID: "middle", kept: ["g"])
        XCTAssertEqual(store.currentID, "small")
        // Keep all suggestions queues in the order shown, so Ready to clear lists them the same way.
        store.reopen(groupID: "big", open: false)
        store.reopen(groupID: "middle", open: false)
        store.currentID = nil
        XCTAssertEqual(store.queueAllSuggestions(), 3)
        XCTAssertEqual(store.queuedGroups.map(\.id), ["big", "middle", "small"])
    }
}
