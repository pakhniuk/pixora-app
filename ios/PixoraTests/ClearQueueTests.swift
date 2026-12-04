import XCTest

@testable import Pixora

@MainActor final class ClearQueueTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func demoGroup(_ id: String, _ ids: [String]) -> PhotoGroup {
        let shots = ids.map {
            Shot(
                id: $0, assetIdentifier: nil, label: $0, created: nil, modified: nil,
                signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 0), demoImage: "lake")
        }
        return PhotoGroup(id: id, title: id, shots: shots, bestID: ids[0], kept: [ids[0]])
    }

    func testDecidingAGroupQueuesItsExtrasAndOpensTheNextGroup() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b", "c"]), makeGroup("g2", ["d", "e"])]
        store.currentID = "g1"
        store.queue(groupID: "g1", kept: ["a", "b"])
        XCTAssertEqual(store.queuedGroups.map(\.id), ["g1"])
        XCTAssertEqual(store.queuedGroups[0].extras.map(\.id), ["c"])
        XCTAssertEqual(store.pendingGroups.map(\.id), ["g2"])
        XCTAssertEqual(store.currentID, "g2")
        XCTAssertFalse(store.groups[0].reviewed)

        store.unqueue(groupID: "g1")
        XCTAssertTrue(store.queuedGroups.isEmpty)
        XCTAssertEqual(store.pendingGroups.map(\.id), ["g1", "g2"])
    }

    func testDecidingFromHomeStaysOnHome() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"])]
        store.queue(groupID: "g1", kept: ["a"])
        XCTAssertNil(store.currentID)
    }

    func testKeepingEveryPhotoFinishesTheGroupWithoutQueueing() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"])]
        store.queue(groupID: "g1", kept: ["a", "b"])
        XCTAssertTrue(store.groups[0].reviewed)
        XCTAssertTrue(store.queuedGroups.isEmpty)
    }

    func testABatchStopsAtTheLimitButNeverLeavesALargeGroupStuck() {
        let store = LibraryStore(directory: directory)
        let big = makeGroup("big", (0...LibraryStore.maxBatch + 5).map { "b\($0)" })
        store.groups = [big, makeGroup("small", ["s1", "s2"])]
        store.queue(groupID: "big", kept: ["b0"])
        store.queue(groupID: "small", kept: ["s1"])
        XCTAssertEqual(store.nextBatch.map(\.id), ["big"])

        store.unqueue(groupID: "big")
        XCTAssertEqual(store.nextBatch.map(\.id), ["small"])
    }

    func testDeletingDemoGroupsFinishesThemWithoutPhotos() async throws {
        let store = LibraryStore(directory: directory)
        store.groups = [demoGroup("d1", ["x1", "x2", "x3"]), demoGroup("d2", ["y1", "y2"])]
        store.queue(groupID: "d1", kept: ["x2"])
        store.queue(groupID: "d2", kept: ["y1"])
        let deleted = try await store.deleteQueued()
        XCTAssertEqual(deleted, 3)
        XCTAssertTrue(store.queuedGroups.isEmpty)
        XCTAssertEqual(store.groups.map(\.shots.count), [1, 1])
        XCTAssertEqual(store.groups[0].bestID, "x2")
        XCTAssertTrue(store.groups.allSatisfy(\.reviewed))
        XCTAssertTrue(store.pending.isEmpty)
    }

    func testAJournalForSeveralGroupsIsRecoveredGroupByGroup() throws {
        var first = makeGroup("g1", ["a", "b"])
        first.queuedAt = Date()
        var second = makeGroup("g2", ["c", "d"])
        second.queuedAt = Date()
        let saved = SavedLibrary(
            groups: [first, second],
            journal: [
                PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"]),
                PendingDeletion(groupID: "g2", kept: ["c"], removed: ["d"]),
            ])
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        XCTAssertEqual(store.pending.count, 2)
        // Photos removed the first group's extra but not the second's.
        store.resolvePending(present: ["a", "c", "d"])
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertTrue(store.groups[0].reviewed)
        XCTAssertEqual(store.groups[0].shots.map(\.id), ["a"])
        XCTAssertFalse(store.groups[1].reviewed)
        XCTAssertEqual(store.pendingGroups.map(\.id), ["g2"])
    }

    func testAJournalSavedByAnEarlierVersionStillLoads() throws {
        let legacy = """
            {"groups": [], "pending": {"groupID": "g", "kept": ["a"], "removed": ["b"]}}
            """
        let saved = try JSONDecoder().decode(SavedLibrary.self, from: Data(legacy.utf8))
        XCTAssertEqual(saved.journal.map(\.groupID), ["g"])
        let none = try JSONDecoder().decode(SavedLibrary.self, from: Data(#"{"groups": []}"#.utf8))
        XCTAssertTrue(none.journal.isEmpty)
    }

    func testBackReopensTheLastDecidedGroupWithItsChoice() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b", "c"]), makeGroup("g2", ["d", "e"]), makeGroup("g3", ["f", "g"])]
        store.currentID = "g1"
        store.queue(groupID: "g1", kept: ["b"])
        store.skip(groupID: "g2")
        XCTAssertEqual(store.currentID, "g3")
        XCTAssertEqual(store.previousID, "g2")
        store.goBack()
        XCTAssertEqual(store.currentID, "g2")
        store.goBack()
        XCTAssertEqual(store.currentID, "g1")
        XCTAssertEqual(store.groups[0].kept, ["b"])
        XCTAssertTrue(store.queuedGroups.isEmpty)
        XCTAssertNil(store.previousID)
    }

    func testBackReopensAGroupWhoseEveryPhotoWasKept() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"])]
        store.currentID = "g1"
        store.queue(groupID: "g1", kept: ["a", "b"])
        store.goBack()
        XCTAssertEqual(store.currentID, "g1")
        XCTAssertFalse(store.groups[0].reviewed)
    }

    func testClearingAWholeGroupDeletesEveryPhotoAndRemovesTheGroup() async throws {
        let store = LibraryStore(directory: directory)
        store.groups = [demoGroup("d1", ["x1", "x2"]), demoGroup("d2", ["y1", "y2"])]
        store.currentID = "d1"
        store.queue(groupID: "d1", kept: [])
        XCTAssertEqual(store.queuedGroups.first?.extras.count, 2)
        XCTAssertEqual(store.currentID, "d2")
        let deleted = try await store.deleteQueued()
        XCTAssertEqual(deleted, 2)
        XCTAssertEqual(store.groups.map(\.id), ["d2"])
        XCTAssertNil(store.previousID)
    }

    func testAJournalThatClearedAWholeGroupRemovesIt() throws {
        var group = makeGroup("g1", ["a", "b"])
        group.queuedAt = Date()
        let saved = SavedLibrary(
            groups: [group], journal: [PendingDeletion(groupID: "g1", kept: [], removed: ["a", "b"])])
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.resolvePending(present: [])
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertTrue(store.pending.isEmpty)
    }

    func testSizesAddUpForSuggestionsAndTheQueue() throws {
        func sized(_ group: PhotoGroup, _ bytes: [Int64]) -> PhotoGroup {
            var copy = group
            for index in copy.shots.indices { copy.shots[index].bytes = bytes[index] }
            return copy
        }
        let store = LibraryStore(directory: directory)
        store.groups = [
            sized(makeGroup("g1", ["a", "b", "c"]), [10, 20, 30]), sized(makeGroup("g2", ["d", "e"]), [5, 7]),
        ]
        XCTAssertEqual(store.suggestedBytes, 57)
        store.queue(groupID: "g1", kept: ["b"])
        XCTAssertEqual(store.queuedBytes, 40)
        XCTAssertEqual(store.suggestedBytes, 7)
        let saved = try JSONEncoder().encode(store.groups[0].shots[0])
        XCTAssertEqual(try JSONDecoder().decode(Shot.self, from: saved).bytes, 10)
    }

    func testKeepAllSuggestionsQueuesEveryWaitingGroupInOrder() {
        let store = LibraryStore(directory: directory)
        var done = makeGroup("done", ["x", "y"])
        done.reviewed = true
        store.groups = [makeGroup("g1", ["a", "b", "c"]), done, makeGroup("g2", ["d", "e"])]
        store.groups[0].bestID = "b"
        store.groups[0].kept = ["a", "b"]
        XCTAssertEqual(store.queueAllSuggestions(), 2)
        XCTAssertTrue(store.pendingGroups.isEmpty)
        XCTAssertEqual(store.queuedGroups.map(\.id), ["g1", "g2"])
        XCTAssertEqual(store.queuedGroups[0].kept, ["b"])
        XCTAssertEqual(store.queuedGroups.flatMap(\.extras).map(\.id), ["a", "c", "e"])
        XCTAssertTrue(store.groups[1].reviewed)
    }

    func testDecidedAndDoneGroupsCanBeOpenedAgain() {
        let store = LibraryStore(directory: directory)
        store.groups = [
            makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"], reviewed: true),
            makeGroup("g3", ["e"], reviewed: true),
        ]
        store.queue(groupID: "g1", kept: ["b"])
        XCTAssertEqual(store.doneGroups.map(\.id), ["g2", "g3"])
        store.reopen(groupID: "g1")
        XCTAssertEqual(store.currentID, "g1")
        XCTAssertEqual(store.groups[0].kept, ["b"])
        XCTAssertTrue(store.queuedGroups.isEmpty)
        store.reopen(groupID: "g2")
        XCTAssertEqual(store.currentID, "g2")
        XCTAssertEqual(store.pendingGroups.map(\.id), ["g1", "g2"])
    }

    private func protectedGroup() -> PhotoGroup {
        var group = makeGroup("g1", ["a", "b", "c", "d"])
        group.shots[1].favorite = true
        group.shots[2].edited = true
        return group
    }

    func testFavoritesAndEditedPhotosAreAlwaysKept() {
        let store = LibraryStore(directory: directory)
        store.groups = [protectedGroup(), makeGroup("g2", ["e", "f"])]
        XCTAssertEqual(store.groups[0].protectedIDs, ["b", "c"])
        store.applyProtection()
        XCTAssertEqual(store.groups[0].kept, ["a", "b", "c"])
        store.toggle(store.groups[0].shots[1], in: "g1")
        XCTAssertTrue(store.groups[0].kept.contains("b"))
        store.queue(groupID: "g1", kept: [])
        XCTAssertEqual(store.queuedGroups[0].extras.map(\.id), ["a", "d"])
        store.unqueue(groupID: "g1")
        store.queueAllSuggestions()
        XCTAssertEqual(store.queuedGroups[0].extras.map(\.id), ["d"])
    }

    func testAGroupOfProtectedPhotosNeedsNoReview() {
        var group = makeGroup("g1", ["a", "b"])
        group.shots[0].favorite = true
        group.shots[1].edited = true
        XCTAssertFalse(group.needsReview)
    }

    func testADecidedGroupWhoseExtraBecameAFavoriteIsFinished() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"])]
        store.queue(groupID: "g1", kept: ["a"])
        store.groups[0].shots[1].favorite = true
        store.applyProtection()
        XCTAssertTrue(store.queuedGroups.isEmpty)
        XCTAssertTrue(store.groups[0].reviewed)
        XCTAssertEqual(store.groups[0].kept, ["a", "b"])
    }

    func testNewGroupsStartWithProtectedPhotosKept() {
        var shots = ["a", "b", "c"].map { makeShot($0) }
        shots[2].favorite = true
        let groups = PhotoGrouping.merge(clusters: [shots], previous: [])
        XCTAssertTrue(groups[0].kept.contains("c"))
        XCTAssertTrue(groups[0].kept.contains(groups[0].bestID))
    }

    func testADeleteIsSummarisedAndOnlyRealPhotosAddToTheTotal() async throws {
        let store = LibraryStore(directory: directory)
        var groups = [demoGroup("d1", ["x1", "x2", "x3"])]
        for index in groups[0].shots.indices { groups[0].shots[index].bytes = 100 }
        store.groups = groups
        store.queue(groupID: "d1", kept: ["x1"])
        try await store.deleteQueued()
        XCTAssertEqual(store.lastDeletion?.photos, 2)
        XCTAssertEqual(store.lastDeletion?.groups, 1)
        XCTAssertEqual(store.lastDeletion?.bytes, 200)
        XCTAssertEqual(store.lastDeletion?.demo, true)
        XCTAssertEqual(store.cleared, ClearedTotals())
    }

    func testClearedTotalsAreSavedAndOlderFilesStillLoad() throws {
        let saved = SavedLibrary(groups: [], cleared: ClearedTotals(photos: 12, bytes: 3_000))
        let decoded = try JSONDecoder().decode(SavedLibrary.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded.cleared, ClearedTotals(photos: 12, bytes: 3_000))
        let older = try JSONDecoder().decode(SavedLibrary.self, from: Data(#"{"groups": [], "journal": []}"#.utf8))
        XCTAssertEqual(older.cleared, ClearedTotals())
    }
}
