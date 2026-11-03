import XCTest

@testable import Pixora

@MainActor final class LibraryStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
        StubURLProtocol.requestCount = 0
        StubURLProtocol.handler = nil
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> LibraryStore {
        LibraryStore(directory: directory, session: StubURLProtocol.session())
    }

    func testStartsEmptyInItsOwnDirectory() {
        XCTAssertTrue(makeStore().groups.isEmpty)
    }

    func testLonePhotosAreLeftOutOfNewGroups() {
        let merged = PhotoGrouping.merge(
            clusters: [[makeShot("lone")], [makeShot("a"), makeShot("b")]], previous: [])
        XCTAssertEqual(merged.map(\.title), ["Similar photos 1"])
        XCTAssertEqual(merged.first?.shots.map(\.id), ["a", "b"])
    }

    func testFinishedGroupStaysReviewedAfterRescan() {
        // Group "old" had a, b and c. The owner deleted c, so its ID no longer matches a and b.
        var finished = makeGroup("old", ["a", "b"], reviewed: true)
        finished.title = "Beach"
        let merged = PhotoGrouping.merge(clusters: [[makeShot("a"), makeShot("b")]], previous: [finished])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.reviewed, true)
        XCTAssertEqual(merged.first?.title, "Beach")
        XCTAssertEqual(merged.first?.kept, ["a", "b"])
        XCTAssertEqual(merged.filter(\.needsReview).count, 0)
    }

    func testNewSimilarPhotoReopensAFinishedGroup() {
        let finished = makeGroup("old", ["a", "b"], reviewed: true)
        let merged = PhotoGrouping.merge(
            clusters: [[makeShot("a"), makeShot("b"), makeShot("new")]], previous: [finished])
        XCTAssertEqual(merged.first?.reviewed, false)
    }

    func testEditedPhotoReopensAFinishedGroup() {
        let finished = makeGroup("old", ["a", "b"], reviewed: true)
        let edited = makeShot("b", modified: Date(timeIntervalSince1970: 999))
        let merged = PhotoGrouping.merge(clusters: [[makeShot("a"), edited]], previous: [finished])
        XCTAssertEqual(merged.first?.reviewed, false)
    }

    func testPendingPicksSurviveRescan() {
        var pendingGroup = PhotoGrouping.merge(clusters: [[makeShot("a"), makeShot("b")]], previous: [])[0]
        pendingGroup.kept = ["b"]
        pendingGroup.manuallyEdited = true
        let merged = PhotoGrouping.merge(clusters: [[makeShot("a"), makeShot("b")]], previous: [pendingGroup])
        XCTAssertEqual(merged.first?.kept, ["b"])
        XCTAssertEqual(merged.first?.reviewed, false)
    }

    func testSavedLonePhotoGroupIsNotPendingOrCurrent() {
        let store = makeStore()
        store.groups = [makeGroup("lone", ["x"]), makeGroup("pair", ["a", "b"])]
        XCTAssertEqual(store.pendingGroups.map(\.id), ["pair"])
        store.currentID = "lone"
        XCTAssertNil(store.current)
    }
}
