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

    func testSavedLonePhotoGroupIsNotPendingOrCurrent() {
        let store = makeStore()
        store.groups = [makeGroup("lone", ["x"]), makeGroup("pair", ["a", "b"])]
        XCTAssertEqual(store.pendingGroups.map(\.id), ["pair"])
        store.currentID = "lone"
        XCTAssertNil(store.current)
    }
}
