import Combine
import XCTest

@testable import Pixora

/// The deletion journal against everything else that changes groups: scans, regroups, review
/// choices and recovery. Covers the races found in the first-beta QA review.
@MainActor final class JournalSafetyTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(condition(), "Timed out", file: file, line: line)
    }

    private func queuedStore() -> LibraryStore {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g1", ["a", "b"]), makeGroup("g2", ["c", "d"])]
        store.queue(groupID: "g1", kept: ["a"])
        return store
    }

    // MARK: Delete waits for scans and regroups

    func testDeleteWaitsWhileAScanRuns() async {
        let store = queuedStore()
        store.scanning = true
        XCTAssertFalse(store.canDelete)
        do {
            try await store.deleteQueued()
            XCTFail("Delete must wait for the scan")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("still sorting"))
        }
        XCTAssertTrue(store.pending.isEmpty, "no journal is written")
        XCTAssertEqual(store.queuedGroups.map(\.id), ["g1"], "the decision is still waiting")
    }

    func testDeleteWaitsWhileARegroupRuns() async {
        let store = queuedStore()
        store.regroupID = UUID()
        XCTAssertFalse(store.canDelete)
        do {
            try await store.deleteQueued()
            XCTFail("Delete must wait for the regroup")
        } catch {}
        XCTAssertTrue(store.pending.isEmpty)
    }

    func testDeleteIsAllowedWhenNothingElseRuns() {
        XCTAssertTrue(queuedStore().canDelete)
    }

    // MARK: Review waits for the journal

    func testReviewChoicesWaitWhileADeletionIsUnverified() {
        let store = queuedStore()
        store.pending = [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])]
        let before = store.groups
        store.queue(groupID: "g2", kept: ["c"])
        store.toggle(store.groups[1].shots[1], in: "g2")
        store.unqueue(groupID: "g1")
        store.reopen(groupID: "g1")
        store.goBack()
        XCTAssertEqual(store.queueAllSuggestions(), 0)
        XCTAssertEqual(Self.state(store.groups), Self.state(before), "the journal's groups are untouched")
    }

    func testCleanupPicksWaitWhileADeletionIsUnverified() {
        let store = LibraryStore(directory: directory)
        var screenshot = makeShot("s1")
        screenshot.screenshot = true
        store.scanned = [screenshot]
        store.pending = [PendingDeletion(groupID: "other", kept: [], removed: ["x"])]
        store.clear(["s1"], in: .screenshots)
        XCTAssertTrue(store.groups.isEmpty)
    }

    private static func state(_ groups: [PhotoGroup]) -> [String] {
        groups.map { "\($0.id) \($0.kept.sorted()) \($0.queued) \($0.reviewed)" }
    }

    // MARK: Recovery

    func testARecoveredDeletionIsCountedOnceAndExplained() {
        let store = queuedStore()
        store.groups[0].shots[1].bytes = 4_000
        let before = store.cleared
        store.pending = [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])]
        store.resolvePending(present: ["a"])
        XCTAssertEqual(store.cleared.photos, before.photos + 1)
        XCTAssertEqual(store.cleared.bytes, before.bytes + 4_000)
        XCTAssertEqual(store.lastDeletion?.photos, 1)
        XCTAssertEqual(store.lastDeletion?.bytes, 4_000)
        // Resolving again changes nothing: the journal is gone.
        store.resolvePending(present: ["a"])
        XCTAssertEqual(store.cleared.photos, before.photos + 1)
    }

    func testARecoveredDeletionThatDidNotHappenCountsNothing() {
        let store = queuedStore()
        let before = store.cleared
        store.pending = [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])]
        // The person cancelled the iOS confirmation: both photos are still there.
        store.resolvePending(present: ["a", "b"])
        XCTAssertEqual(store.cleared, before)
        XCTAssertNil(store.lastDeletion)
        XCTAssertEqual(store.pendingGroups.map(\.id).sorted(), ["g1", "g2"], "back for review")
    }

    func testAnUncheckableDeletionCanGoBackForReview() {
        let store = queuedStore()
        let before = store.cleared
        store.pending = [PendingDeletion(groupID: "g1", kept: ["a"], removed: ["b"])]
        store.returnUnverified()
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.cleared, before, "nothing is counted as deleted")
        XCTAssertEqual(store.groups.map(\.shots.count), [2, 2], "no photo is forgotten")
        XCTAssertEqual(store.groups[0].kept, ["a"], "the earlier choice is offered again")
        XCTAssertTrue(store.groups[0].needsReview)
        XCTAssertTrue(store.queuedGroups.isEmpty)
    }

    func testAnUncheckableCleanupPickGoesBackToItsSection() {
        let store = LibraryStore(directory: directory)
        var screenshot = makeShot("s1")
        screenshot.screenshot = true
        store.scanned = [screenshot]
        store.clear(["s1"], in: .screenshots)
        store.pending = [PendingDeletion(groupID: "cleanup-screenshots", kept: [], removed: ["s1"])]
        store.returnUnverified()
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertEqual(store.candidates(.screenshots).map(\.id), ["s1"])
    }

    func testTheUnverifiedMessageSaysWhatToDo() {
        let store = LibraryStore(directory: directory)
        // Tests run without Photos access, as with limited access: a scan alone cannot settle it.
        XCTAssertTrue(store.unverifiedMessage.contains("Full Access"))
        XCTAssertTrue(store.unverifiedMessage.contains("put those photos back"))
    }

    // MARK: Regrouping

    private func shot(_ id: String, at seconds: TimeInterval) -> Shot {
        Shot(
            id: id, assetIdentifier: "asset-\(id)", label: id, created: Date(timeIntervalSince1970: seconds),
            modified: Date(timeIntervalSince1970: 1),
            signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 1), demoImage: nil,
            features: ShotFeatures(printData: ShotFeatures.encode([1, 0]), printRevision: "test"))
    }

    func testEachRegroupHasItsOwnGeneration() async throws {
        let database = try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite"))
        try database.save([shot("a", at: 0), shot("b", at: 1), shot("c", at: 2)])
        let store = LibraryStore(directory: directory)
        await waitUntil { !store.measuring }
        let start = store.generation
        store.regroup(level: .sameMoment)
        let first = store.generation
        XCTAssertNotEqual(first, start)
        XCTAssertEqual(store.regroupID, first)
        store.regroup(level: .standard)
        XCTAssertNotEqual(store.generation, first, "only the latest choice may apply")
        await waitUntil { !store.regrouping }
        XCTAssertFalse(store.groups.isEmpty)
    }

    func testARegroupNoticesChoicesMadeWhileItRan() {
        let before = [makeGroup("g1", ["a", "b"])]
        var after = before
        XCTAssertEqual(LibraryStore.decisions(before), LibraryStore.decisions(after))
        after[0].kept = ["a", "b"]
        XCTAssertNotEqual(LibraryStore.decisions(before), LibraryStore.decisions(after))
        after = before
        after[0].queuedAt = Date()
        XCTAssertNotEqual(LibraryStore.decisions(before), LibraryStore.decisions(after))
    }

    // MARK: Keep all

    func testKeepAllPublishesTheGroupsOnce() {
        let store = LibraryStore(directory: directory)
        store.groups = (0..<50).map { makeGroup("g\($0)", ["a\($0)", "b\($0)"]) }
        var changes = 0
        let watch = store.$groups.dropFirst().sink { _ in changes += 1 }
        XCTAssertEqual(store.queueAllSuggestions(), 50)
        watch.cancel()
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(store.queuedGroups.count, 50)
        XCTAssertEqual(store.queuedGroups.first?.id, store.queuedGroups.map(\.id).first, "kept in review order")
    }
}
