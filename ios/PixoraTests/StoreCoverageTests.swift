import XCTest

@testable import Pixora

/// Store behaviour that runs without Photos: applying what Photos reported, regrouping,
/// refusing unsafe deletions and going back.
@MainActor final class StoreCoverageTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Waits for work the store starts on its own, such as a regroup.
    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(condition(), "Timed out", file: file, line: line)
    }

    // MARK: What Photos reports

    func testPhotoDetailsAreStoredAndProtectedPhotosKept() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b", "c"])]
        let changed = store.apply([
            "a": PhotoSizes.Details(favorite: false, bytes: 100, edited: false),
            "b": PhotoSizes.Details(favorite: true, bytes: 200, edited: false),
            "c": PhotoSizes.Details(favorite: false, bytes: 300, edited: true),
        ])
        XCTAssertEqual(changed, ["a", "b", "c"])
        XCTAssertEqual(store.groups[0].shots.map(\.bytes), [100, 200, 300])
        XCTAssertEqual(store.groups[0].kept, ["a", "b", "c"], "the favorite and the edited photo are kept")
        XCTAssertEqual(store.apply(["a": PhotoSizes.Details(favorite: false)]), [], "nothing new to save")
    }

    func testAFavoriteRemovedInPhotosIsNoLongerProtected() {
        let store = LibraryStore(directory: directory)
        var group = makeGroup("g1", ["a", "b"])
        group.shots[1].favorite = true
        store.groups = [group]
        // Only whether it is a favorite is read again; size and edits are kept as they were.
        store.apply(["b": PhotoSizes.Details(favorite: false)])
        XCTAssertEqual(store.groups[0].shots[1].favorite, false)
        XCTAssertNil(store.groups[0].shots[1].edited)
        XCTAssertTrue(store.groups[0].clearable.contains { $0.id == "b" })
    }

    // MARK: Regrouping

    private func shot(_ id: String, at seconds: TimeInterval) -> Shot {
        Shot(
            id: id, assetIdentifier: "asset-\(id)", label: id, created: Date(timeIntervalSince1970: seconds),
            modified: Date(timeIntervalSince1970: 1),
            signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 1), demoImage: nil,
            features: ShotFeatures(printData: ShotFeatures.encode([1, 0]), printRevision: "test"))
    }

    func testRegroupingUsesTheLastScanWithoutReadingPhotos() async throws {
        let database = try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite"))
        try database.save([shot("a", at: 0), shot("b", at: 1), shot("c", at: 2)])
        let store = LibraryStore(directory: directory)
        XCTAssertEqual(store.scanned.count, 3)
        XCTAssertTrue(store.groups.isEmpty)
        store.regroup(level: .sameMoment)
        await waitUntil { !store.groups.isEmpty }
        XCTAssertEqual(store.groups.first?.shots.count, 3)
        XCTAssertNil(store.currentID)
    }

    func testGroupsLeftBehindByAnInterruptedScanAreRebuiltOnLaunch() async throws {
        let database = try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite"))
        try database.save([shot("a", at: 0), shot("b", at: 1)])
        // Groups were last built from fewer photos than the scan holds.
        let saved = SavedLibrary(groups: [], groupedCount: 1)
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        await waitUntil { !store.groups.isEmpty }
        XCTAssertEqual(store.pendingGroups.count, 1)
        try await store.persist()

        // Once grouped, the next launch leaves the groups alone.
        let again = LibraryStore(directory: directory)
        store.queue(groupID: store.groups[0].id, kept: ["a"])
        try await store.persist()
        XCTAssertNil(again.activity)
        XCTAssertEqual(LibraryStore(directory: directory).queuedGroups.count, 1)
    }

    func testRegroupingLeavesDemoPhotosAlone() async throws {
        let database = try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite"))
        try database.save([shot("a", at: 0), shot("b", at: 1)])
        let store = LibraryStore(directory: directory)
        store.demo()
        let demo = store.groups.map(\.id)
        store.regroup(level: .sameMoment)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(store.groups.map(\.id), demo)
    }

    // MARK: Deleting

    func testNothingIsDeletedWhileAnEarlierDeletionIsUnconfirmed() async throws {
        var group = makeGroup("g1", ["a", "b"])
        group.queuedAt = Date()
        let saved = SavedLibrary(
            groups: [group, makeGroup("g2", ["c", "d"])],
            journal: [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])])
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.queue(groupID: "g2", kept: ["c"])
        do {
            try await store.deleteQueued()
            XCTFail("Expected the deletion to be refused")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("previous deletion"))
        }
        XCTAssertEqual(store.pending.count, 1, "the earlier journal is kept")
        XCTAssertNil(store.lastDeletion)
    }

    func testAPhotosFailureKeepsEveryGroupQueuedAndClearsTheJournal() async {
        // Photos cannot find these assets, so it refuses before deleting anything.
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"])]
        store.queue(groupID: "g1", kept: ["a"])
        store.queue(groupID: "g2", kept: ["c"])
        do {
            try await store.deleteQueued()
            XCTFail("Expected Photos to refuse")
        } catch {}
        XCTAssertEqual(store.queuedGroups.map(\.id), ["g1", "g2"])
        XCTAssertEqual(store.groups.map(\.shots.count), [2, 2])
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertFalse(store.deleting)
        XCTAssertEqual(store.cleared, ClearedTotals())
        XCTAssertNil(store.lastDeletion)
    }

    func testClearingTheScanIsRefusedWhileADeletionIsUnconfirmed() throws {
        let saved = SavedLibrary(
            groups: [makeGroup("g1", ["a", "b"])],
            journal: [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])])
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.clearScan()
        XCTAssertEqual(store.groups.count, 1)
        XCTAssertNotNil(store.message)

        let fresh = LibraryStore(directory: try makeTemporaryDirectory())
        fresh.groups = [makeGroup("g1", ["a", "b"])]
        fresh.clearScan()
        XCTAssertTrue(fresh.groups.isEmpty)
        XCTAssertNil(fresh.lastScan)
    }

    // MARK: Photos deleted elsewhere

    func testPhotosDeletedElsewhereLeaveGroupsAndTheScan() throws {
        let database = try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite"))
        try database.save(["a", "b", "c", "d", "e", "f", "g"].map { makeShot($0) })
        var decided = makeGroup("decided", ["d", "e"])
        decided.kept = ["d"]
        decided.queuedAt = Date()
        try JSONEncoder().encode(
            SavedLibrary(
                groups: [makeGroup("open", ["a", "b", "c"]), decided, makeGroup("gone", ["f", "g"])], groupedCount: 7)
        ).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.removeMissing(["a", "e", "f", "g"])
        XCTAssertEqual(store.groups.map(\.id), ["open", "decided"], "an empty group is removed")
        XCTAssertEqual(store.groups[0].shots.map(\.id), ["b", "c"])
        XCTAssertEqual(store.groups[0].bestID, "b")
        XCTAssertEqual(store.groups[0].kept, ["b"], "a new suggestion, not Clear all")
        XCTAssertTrue(store.groups[1].reviewed, "nothing left to clear: finished")
        XCTAssertEqual(store.scanned.map(\.id).sorted(), ["b", "c", "d"])
        XCTAssertEqual(LibraryStore(directory: directory).scanned.count, 3, "gone from the database too")
    }

    func testNothingIsDroppedWhileADeletionNeedsVerifying() throws {
        try JSONEncoder().encode(
            SavedLibrary(
                groups: [makeGroup("g1", ["a", "b"])],
                journal: [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])])
        ).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.removeMissing(["b"])
        XCTAssertEqual(store.groups[0].shots.count, 2)
    }

    // MARK: Going back

    func testBackSkipsAGroupThatCanNoLongerBeReviewedAndLeavesItAsItWas() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"]), makeGroup("g3", ["e", "f"])]
        store.currentID = "g1"
        store.queue(groupID: "g1", kept: ["a"])
        store.queue(groupID: "g2", kept: ["c", "d"])
        // Since then every photo of g2 became a favorite: there is nothing left to decide.
        for index in store.groups[1].shots.indices { store.groups[1].shots[index].favorite = true }
        XCTAssertEqual(store.currentID, "g3")
        store.goBack()
        XCTAssertEqual(store.currentID, "g1")
        XCTAssertTrue(store.groups[1].reviewed, "g2 stays finished instead of disappearing")
    }

    func testBackForgetsGroupsThatNoLongerExist() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"])]
        store.currentID = "g1"
        store.skip(groupID: "g1")
        store.groups.removeAll { $0.id == "g1" }
        XCTAssertNil(store.previousID)
        store.goBack()
        XCTAssertEqual(store.currentID, "g2")
    }

    // MARK: Messages

    func testErrorsReadAsTheirMessage() {
        XCTAssertEqual(AppFailure.message("Try again.").errorDescription, "Try again.")
    }
}
