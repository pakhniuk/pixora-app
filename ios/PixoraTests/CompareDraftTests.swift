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

    func testCompareOpensOnTheSuggestedPhotoEvenAfterAFavorite() {
        let shots = ["fav", "a", "best"].map { makeShot($0) }
        // The Favorite is marked too, since it is always kept, but the suggestion is what to check.
        XCTAssertEqual(CompareDraft.openingIndex(shots: shots, bestID: "best", marked: ["fav", "best"]), 2)
        // A suggestion set aside: the first photo still marked.
        XCTAssertEqual(CompareDraft.openingIndex(shots: shots, bestID: "best", marked: ["fav", "a"]), 0)
        XCTAssertEqual(CompareDraft.openingIndex(shots: shots, bestID: "best", marked: []), 0)
    }

    func testCompareReopensOnThePhotoLastLookedAt() {
        let shots = ["fav", "a", "best"].map { makeShot($0) }
        let index = CompareDraft.openingIndex(shots: shots, bestID: "best", marked: ["best"], inspected: "a")
        XCTAssertEqual(index, 1)
        // A photo set aside since then is no longer in Compare: back to the suggestion.
        let left = shots.filter { $0.id != "a" }
        XCTAssertEqual(CompareDraft.openingIndex(shots: left, bestID: "best", marked: ["best"], inspected: "a"), 1)
    }

    func testClearingEveryMarkInCompareIsKeptOnReentry() {
        var group = makeGroup("g", ["a", "b", "c"])
        group.shots[2].favorite = true
        var draft = CompareDraft.start(group, setAside: [])
        draft.toggleMark(group.shots[0], in: group)
        XCTAssertTrue(draft.emptiedInCompare)
        draft.prepare(for: group)
        // Only the Favorite stays; the suggestion is not marked again behind the person's back.
        XCTAssertEqual(draft.kept(in: group), ["c"])
        // A protected photo cannot be unmarked.
        draft.toggleMark(group.shots[2], in: group)
        XCTAssertEqual(draft.kept(in: group), ["c"])
        // Setting a photo aside in the list is a new choice, so the suggestion returns.
        draft.toggleAside(group.shots[1])
        draft.prepare(for: group)
        XCTAssertEqual(draft.kept(in: group), ["a", "c"])
    }

    func testThePhotoLabelNamesEachState() {
        var shot = makeShot("a")
        XCTAssertEqual(CompareDraft.status(of: shot, kept: true), "Kept")
        XCTAssertEqual(CompareDraft.status(of: shot, kept: false), "To clear")
        shot.favorite = true
        XCTAssertEqual(CompareDraft.status(of: shot, kept: true), "Favorite · always kept")
        shot.favorite = false
        shot.edited = true
        XCTAssertEqual(CompareDraft.status(of: shot, kept: true), "Edited · always kept")
    }

    func testAGroupCardSaysWhatKeepSuggestedClears() {
        XCTAssertEqual(StudioPendingGroupCard.outcome(photos: 4, clearing: 3, bytes: 0), "4 photos · 3 to clear")
        XCTAssertTrue(StudioPendingGroupCard.outcome(photos: 4, clearing: 3, bytes: 12_000_000).hasSuffix("12 MB"))
    }

    func testShowMoreAddsOnePageOrWhatIsLeft() {
        XCTAssertEqual(GroupPage.more(shown: 30, total: 30), 0)
        XCTAssertEqual(GroupPage.more(shown: 30, total: 45), 15)
        XCTAssertEqual(GroupPage.more(shown: 30, total: 200), 30)
        // After decisions the list can be shorter than what is shown.
        XCTAssertEqual(GroupPage.more(shown: 60, total: 20), 0)
    }

    func testTheSuggestedPhotoComesFirst() {
        var group = makeGroup("g", ["a", "b", "c"])
        group.bestID = "b"
        XCTAssertEqual(group.suggestedFirst.map(\.id), ["b", "a", "c"])
        // Compare walks the same order, so it opens on the first photo of the strip.
        let shots = CompareDraft.candidates(group, setAside: ["c"])
        XCTAssertEqual(shots.map(\.id), ["b", "a"])
        XCTAssertEqual(CompareDraft.openingIndex(shots: shots, bestID: "b", marked: ["b"]), 0)
        group.bestID = "a"
        XCTAssertEqual(group.suggestedFirst.map(\.id), ["a", "b", "c"])
    }
}
