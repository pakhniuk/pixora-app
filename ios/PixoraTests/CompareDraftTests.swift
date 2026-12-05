import XCTest

@testable import Pixora

final class CompareDraftTests: XCTestCase {
    func testCompareStartsWithTheSuggestionMarked() {
        let group = makeGroup("g", ["a", "b", "c"])
        let draft = CompareDraft.start(group, setAside: [])
        XCTAssertEqual(draft.marked, ["a"])
        XCTAssertEqual(draft.kept(in: group), ["a"])
        XCTAssertEqual(draft.clearing(in: group), 2)
    }

    func testSetAsidePhotosLeaveCompareAndAreCleared() {
        let group = makeGroup("g", ["a", "b", "c", "d"])
        var draft = CompareDraft.start(group, setAside: [])
        draft.toggleAside(group.shots[2])
        XCTAssertEqual(CompareDraft.candidates(group, setAside: draft.setAside).map(\.id), ["a", "b", "d"])
        draft.marked.insert("b")
        XCTAssertEqual(draft.kept(in: group), ["a", "b"])
        XCTAssertEqual(draft.clearing(in: group), 2)
        draft.toggleAside(group.shots[2])
        XCTAssertTrue(draft.setAside.isEmpty)
    }

    func testSettingTheSuggestionAsideMarksTheFirstPhotoLeft() {
        let group = makeGroup("g", ["a", "b", "c"])
        var draft = CompareDraft.start(group, setAside: [])
        draft.toggleAside(group.shots[0])
        // A set-aside photo is never kept, even if it was marked before.
        XCTAssertTrue(draft.kept(in: group).isEmpty)
        draft.prepare(for: group)
        XCTAssertEqual(draft.kept(in: group), ["b"])
        XCTAssertEqual(draft.setAside, ["a"])
    }

    func testPrepareKeepsMarksMadeInAnEarlierCompare() {
        let group = makeGroup("g", ["a", "b", "c"])
        var draft = CompareDraft.start(group, setAside: [])
        draft.marked = ["b", "c"]
        draft.prepare(for: group)
        XCTAssertEqual(draft.marked, ["b", "c"])
    }

    func testEveryPhotoSetAsideStillLeavesSomethingToCompare() {
        let group = makeGroup("g", ["a", "b"])
        let all: Set<String> = ["a", "b"]
        XCTAssertEqual(CompareDraft.candidates(group, setAside: all).map(\.id), ["a", "b"])
    }

    func testFavoritesCannotBeSetAsideAndAreAlwaysKept() {
        var group = makeGroup("g", ["a", "b", "c"])
        group.shots[2].favorite = true
        var draft = CompareDraft.start(group, setAside: [])
        XCTAssertEqual(draft.marked, ["a", "c"])
        draft.toggleAside(group.shots[2])
        XCTAssertTrue(draft.setAside.isEmpty)
        draft.marked = []
        XCTAssertEqual(draft.kept(in: group), ["c"])
    }
}
