import XCTest

@testable import Pixora

@MainActor final class NewPhotoCheckTests: XCTestCase {
    func testCountsOnlyNewPhotosInGroupsStillToReview() {
        var cleanup = makeGroup("screens", ["s1", "s2"])
        cleanup.cleanup = .screenshots
        let groups = [
            makeGroup("waiting", ["old", "new1", "new2"]),
            makeGroup("decided", ["new3", "new4"], reviewed: true),
            makeGroup("lone", ["new5"]),
            cleanup,
        ]
        let found = NewPhotoCheck.newSimilar(
            in: groups, newIDs: ["new1", "new2", "new3", "new4", "new5", "s1", "s2"])
        XCTAssertEqual(found, 2)
    }

    func testNothingNewMeansNothingToSay() {
        XCTAssertEqual(NewPhotoCheck.newSimilar(in: [makeGroup("g", ["a", "b"])], newIDs: []), 0)
    }

    func testNoteSaysHowManyAndThatNothingIsDeleted() {
        let note = NewPhotoCheck.note(photos: 47)
        XCTAssertEqual(note.title, "47 new similar photos")
        XCTAssertTrue(note.body.contains("Nothing is deleted"))
        XCTAssertEqual(NewPhotoCheck.note(photos: 1).title, "1 new similar photo")
    }

    func testNotifiesOnlyAboveTheMinimumAndAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(
            NewPhotoCheck.shouldNotify(unnotified: NewPhotoCheck.minimum - 1, lastNotified: nil, now: now))
        XCTAssertTrue(NewPhotoCheck.shouldNotify(unnotified: NewPhotoCheck.minimum, lastNotified: nil, now: now))
        XCTAssertFalse(
            NewPhotoCheck.shouldNotify(unnotified: 50, lastNotified: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(
            NewPhotoCheck.shouldNotify(
                unnotified: 50, lastNotified: now.addingTimeInterval(-NewPhotoCheck.spacing), now: now))
    }

    func testCheckWaitsForARealScanAndAVerifiedDeletion() throws {
        let store = LibraryStore(directory: try makeTemporaryDirectory())
        store.scanned = []
        store.groups = []
        XCTAssertFalse(store.canCheckNewPhotos, "Nothing scanned yet: the first scan is the person's")
        store.scanned = [makeShot("a"), makeShot("b")]
        store.groups = [makeGroup("g", ["a", "b"])]
        XCTAssertTrue(store.canCheckNewPhotos)
        store.pending = [PendingDeletion(groupID: "g", kept: ["a"], removed: ["b"])]
        XCTAssertFalse(store.canCheckNewPhotos, "The journal describes the groups as they were")
        store.pending = []
        store.scanning = true
        XCTAssertFalse(store.canCheckNewPhotos)
    }

    func testDemoGroupsAreNeverCheckedAgainstPhotos() throws {
        let store = LibraryStore(directory: try makeTemporaryDirectory())
        store.demo()
        store.scanned = [makeShot("a")]
        XCTAssertFalse(store.canCheckNewPhotos)
    }

    func testCheckDoesNotRunWithoutAScan() async throws {
        let store = LibraryStore(directory: try makeTemporaryDirectory())
        store.scanned = []
        let found = await store.checkNewPhotos()
        XCTAssertNil(found)
    }
}
