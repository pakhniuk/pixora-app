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

    func testStartsEmptyInItsOwnDirectory() {
        let store = LibraryStore(directory: directory, session: StubURLProtocol.session())
        XCTAssertTrue(store.groups.isEmpty)
    }
}
