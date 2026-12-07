import XCTest

@testable import Pixora

/// Screenshots, large videos and blurry or dark photos: what each section offers, and how
/// picks wait with the decided groups until they are deleted together.
@MainActor final class CleanupTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func screenshot(_ id: String, day: Double, bytes: Int64 = 1_000) -> Shot {
        var shot = makeShot(id, created: Date(timeIntervalSince1970: day * 86_400))
        shot.screenshot = true
        shot.bytes = bytes
        return shot
    }

    private func video(_ id: String, bytes: Int64) -> Shot {
        var shot = makeShot(id)
        shot.duration = 30
        shot.bytes = bytes
        return shot
    }

    private func photo(
        _ id: String, sharpness: Double, exposure: Double = 0.8, aesthetics: Double?, utility: Bool = false
    )
        -> Shot
    {
        var shot = makeShot(id)
        shot.screenshot = false
        shot.features = ShotFeatures(
            quality: QualitySignals(
                sharpness: sharpness, exposure: exposure, aesthetics: aesthetics, isUtility: utility))
        return shot
    }

    /// A store whose last scan holds these shots, as if Photos had just been scanned.
    private func store(with shots: [Shot], saved: SavedLibrary? = nil) throws -> LibraryStore {
        try ScanDatabase(url: directory.appendingPathComponent("scan.sqlite")).save(shots)
        if let saved {
            try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        }
        return LibraryStore(directory: directory)
    }

    // MARK: Finding low-quality photos

    func testOnlyClearlyBadPhotosCountAsLowQuality() {
        // Values measured on blurred and darkened copies of the demo photos, and on real photos.
        XCTAssertTrue(LowQuality.isPoor(photo("blurred", sharpness: 1.5, aesthetics: -0.9)))
        XCTAssertTrue(LowQuality.isPoor(photo("shaken", sharpness: 3.3, aesthetics: -0.85)))
        XCTAssertTrue(LowQuality.isPoor(photo("dark", sharpness: 4.7, exposure: 0, aesthetics: -0.57)))
        XCTAssertFalse(LowQuality.isPoor(photo("sharp", sharpness: 7, aesthetics: 0.5)))
        XCTAssertFalse(
            LowQuality.isPoor(photo("soft but liked", sharpness: 2, aesthetics: 0.4)), "both signals must agree")
        XCTAssertFalse(LowQuality.isPoor(photo("dim but fine", sharpness: 3.3, exposure: 0, aesthetics: -0.03)))
        XCTAssertFalse(LowQuality.isPoor(photo("disliked but sharp", sharpness: 7, aesthetics: -0.6)))
        XCTAssertFalse(LowQuality.isPoor(photo("receipt", sharpness: 1, aesthetics: -0.9, utility: true)))
        XCTAssertFalse(LowQuality.isPoor(photo("unknown", sharpness: 1, aesthetics: nil)))
        XCTAssertFalse(LowQuality.isPoor(makeShot("old scan")), "photos without signals are never flagged")
        var shot = photo("screenshot", sharpness: 1, aesthetics: -0.9)
        shot.screenshot = true
        XCTAssertFalse(LowQuality.isPoor(shot))
    }

    // MARK: Grouping

    func testScreenshotsAndVideosAreNotGroupedWithPhotos() {
        func shot(_ id: String) -> Shot {
            var shot = makeShot(id)
            shot.features = ShotFeatures(printData: ShotFeatures.encode([1, 0]), printRevision: "test")
            return shot
        }
        var screen = shot("screen")
        screen.screenshot = true
        var clip = shot("clip")
        clip.duration = 10
        XCTAssertEqual(
            PhotoGrouping.clusters(from: [shot("a"), shot("b"), screen, clip], level: .sameMoment)
                .map { Set($0.map(\.id)) }, [["a", "b"]])
        XCTAssertTrue(PhotoGrouping.clusters(from: [screen, clip], level: .sameMoment).allSatisfy { $0.count < 2 })
    }

    func testPicksWaitingToBeDeletedSurviveANewScan() {
        let kept = screenshot("kept", day: 1)
        let changed = screenshot("changed", day: 2)
        var waiting = PhotoGroup(
            id: "cleanup-screenshots", title: "Screenshots", shots: [kept, changed, screenshot("gone", day: 3)],
            bestID: "kept", kept: [], queuedAt: Date(), cleanup: .screenshots)
        var edited = changed
        edited = Shot(
            id: changed.id, assetIdentifier: changed.assetIdentifier, label: changed.label, created: changed.created,
            modified: Date(timeIntervalSince1970: 999), signature: changed.signature, demoImage: nil)
        let carried = PhotoGrouping.carryCleanup([waiting], shots: [kept, edited], similar: [])
        XCTAssertEqual(carried.map { $0.shots.map(\.id) }, [["kept"]], "changed and deleted photos go back")
        waiting.queuedAt = nil
        XCTAssertTrue(PhotoGrouping.carryCleanup([waiting], shots: [kept], similar: []).isEmpty)
    }

    // MARK: Sections

    func testEachSectionOffersItsOwnPhotosInItsOrder() throws {
        var favorite = screenshot("favorite", day: 0)
        favorite.favorite = true
        let similar = [photo("blurry-in-group", sharpness: 1, aesthetics: -0.9), makeShot("twin")]
        let store = try store(
            with: [
                screenshot("new", day: 9), screenshot("old", day: 1), favorite,
                video("small", bytes: 10), video("big", bytes: 900),
                photo("blurry", sharpness: 1, aesthetics: -0.9), photo("fine", sharpness: 7, aesthetics: 0.5),
            ] + similar)
        store.groups = [PhotoGroup(id: "g", title: "g", shots: similar, bestID: "twin", kept: ["twin"])]
        XCTAssertEqual(store.candidates(.screenshots).map(\.id), ["old", "new"], "oldest first, favorites left out")
        XCTAssertEqual(store.candidates(.videos).map(\.id), ["big", "small"], "largest first")
        XCTAssertEqual(store.candidates(.lowQuality).map(\.id), ["blurry"], "a photo in a group is cleared there")

        // Home's Library card: every photo read, the group to review, then each section in Home's order.
        let summary = store.summary
        XCTAssertEqual(summary.photos, 9)
        XCTAssertEqual(summary.groupsToReview, 1)
        // Some photos have no size yet, so Home says it is measuring rather than showing nothing.
        XCTAssertTrue(summary.measuring)
        XCTAssertEqual(summary.categories.map(\.kind), [.lowQuality, .videos, .screenshots])
        XCTAssertEqual(summary.categories.map(\.count), [1, 2, 2])
        XCTAssertEqual(summary.categories[1].bytes, 910)
        XCTAssertEqual(summary.totalBytes, summary.similarBytes + summary.categories.map(\.bytes).reduce(0, +))
        XCTAssertEqual(LibraryDashboard.countText(summary.categories[1]), "2 videos")
        XCTAssertEqual(LibraryDashboard.countText(.init(kind: .screenshots, count: 1, bytes: 0)), "1 screenshot")
        XCTAssertEqual(LibraryDashboard.countText(.init(kind: .lowQuality, count: 0, bytes: 0)), "All sorted")
        // A size never shows as a bare dash: a number, or words that say why there is none.
        XCTAssertTrue(summary.hasItems)
        XCTAssertEqual(LibrarySummary.sizeText(0, measuring: true, hasItems: true), "Measuring…")
        XCTAssertEqual(LibrarySummary.sizeText(0, measuring: false, hasItems: true), "Size unknown")
        XCTAssertEqual(LibrarySummary.sizeText(0, measuring: false, hasItems: false), "Nothing to clear")
        XCTAssertTrue(LibrarySummary.sizeText(910, measuring: true, hasItems: true).hasPrefix("≈ "))
        // A total that leaves out an unsized part says so; videos are named apart from photos.
        XCTAssertTrue(LibrarySummary(photos: 5, groupsToReview: 1, similarBytes: 0, categories: []).totalIsPartial)
        XCTAssertFalse(LibrarySummary(photos: 5, groupsToReview: 1, similarBytes: 9, categories: []).totalIsPartial)
        // Similar photos spins while photos are sorted or its groups have no size yet, never once settled.
        let unsized = LibrarySummary(
            photos: 5, groupsToReview: 1, similarBytes: 0, categories: [], measuring: true)
        XCTAssertTrue(unsized.similarLoading(sorting: false))
        let settled = LibrarySummary(photos: 5, groupsToReview: 1, similarBytes: 9, categories: [])
        XCTAssertTrue(settled.similarLoading(sorting: true))
        XCTAssertFalse(settled.similarLoading(sorting: false))
        XCTAssertFalse(
            LibrarySummary(photos: 5, groupsToReview: 0, similarBytes: 0, categories: [], measuring: true)
                .similarLoading(sorting: false))
        XCTAssertEqual(
            LibrarySummary(photos: 5, videos: 1, groupsToReview: 0, similarBytes: 0, categories: []).scannedText,
            "4 photos and 1 video")
        XCTAssertEqual(
            LibrarySummary(photos: 1, groupsToReview: 0, similarBytes: 0, categories: []).scannedText, "1 photo")
        // The total rolls up from a tenth, so the unit stays and only the digits climb.
        XCTAssertEqual(LibrarySummary.rollStart(244_000_000), 24_400_000)
        XCTAssertEqual(LibrarySummary.rollStart(0), 0)
    }

    func testClearedPicksWaitWithDecidedGroupsAndCanBePutBack() throws {
        let store = try store(with: [screenshot("a", day: 1), screenshot("b", day: 2), screenshot("c", day: 3)])
        store.clear(["a"], in: .screenshots)
        store.clear(["b", "not-a-candidate"], in: .screenshots)
        XCTAssertEqual(store.queuedGroups.map(\.id), ["cleanup-screenshots"])
        XCTAssertEqual(store.queuedGroups.first?.extras.map(\.id), ["a", "b"], "later picks join the same group")
        XCTAssertEqual(store.candidates(.screenshots).map(\.id), ["c"])
        XCTAssertTrue(store.pendingGroups.isEmpty, "a pick is never reviewed like a group")
        XCTAssertEqual(store.queueAllSuggestions(), 0)

        store.reopen(groupID: "cleanup-screenshots")
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertNil(store.currentID)
        XCTAssertEqual(store.candidates(.screenshots).map(\.id), ["a", "b", "c"])
        store.clear(["c"], in: .screenshots)
        store.unqueue(groupID: "cleanup-screenshots")
        XCTAssertTrue(store.groups.isEmpty)
    }

    func testKeptPhotosLeaveTheSectionUntilShownAgain() async throws {
        let store = try store(with: [screenshot("a", day: 1), screenshot("b", day: 2), video("v", bytes: 5)])
        store.keep(["a", "v"])
        XCTAssertEqual(store.candidates(.screenshots).map(\.id), ["b"])
        XCTAssertEqual(store.keptCount(.screenshots), 1)
        XCTAssertEqual(store.keptCount(.videos), 1)
        // save() writes in the background; wait for it, or a slow machine reopens the old file.
        try await store.persist()
        let reopened = LibraryStore(directory: directory)
        XCTAssertEqual(reopened.keptInCleanup, ["a", "v"], "kept photos are remembered")
        reopened.showKeptAgain(.screenshots)
        XCTAssertEqual(reopened.candidates(.screenshots).map(\.id), ["a", "b"])
        XCTAssertEqual(reopened.keptCount(.videos), 1, "other sections are unchanged")
    }

    func testAPhotoThatBecomesAFavoriteLeavesItsPick() throws {
        let store = try store(with: [screenshot("a", day: 1), screenshot("b", day: 2)])
        store.clear(["a", "b"], in: .screenshots)
        store.apply(["a": PhotoSizes.Details(favorite: true)])
        XCTAssertEqual(store.queuedGroups.first?.shots.map(\.id), ["b"])
        store.apply(["b": PhotoSizes.Details(favorite: true)])
        XCTAssertTrue(store.groups.isEmpty, "an empty pick is dropped")
    }

    func testDeletedPicksAreForgotten() async throws {
        // Demo pictures, so Photos is never asked.
        func demo(_ id: String) -> Shot {
            var shot = Shot(
                id: id, assetIdentifier: nil, label: id, created: nil, modified: nil,
                signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 0), demoImage: "lake")
            shot.screenshot = true
            shot.bytes = 10
            return shot
        }
        let store = try store(with: [demo("a"), demo("b")])
        // The launch regroups the scan first; Delete waits for that.
        for _ in 0..<200 where store.regrouping { try await Task.sleep(nanoseconds: 20_000_000) }
        store.keep(["b"])
        store.clear(["a"], in: .screenshots)
        let deleted = try await store.deleteQueued()
        XCTAssertEqual(deleted, 1)
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertEqual(store.scanned.map(\.id), ["b"])
        XCTAssertEqual(store.lastDeletion?.photos, 1)
        XCTAssertEqual(LibraryStore(directory: directory).scanned.map(\.id), ["b"], "gone from the scan database too")
    }

    func testAnUnconfirmedPickIsDroppedOnceVerified() throws {
        let pick = PhotoGroup(
            id: "cleanup-videos", title: "Large videos", shots: [video("a", bytes: 1), video("b", bytes: 2)],
            bestID: "a", kept: [], queuedAt: Date(), cleanup: .videos)
        let store = try store(
            with: [video("a", bytes: 1), video("b", bytes: 2)],
            saved: SavedLibrary(
                groups: [pick], journal: [PendingDeletion(groupID: "cleanup-videos", kept: [], removed: ["a", "b"])]))
        // Photos deleted only one of the two.
        store.resolvePending(present: ["b"])
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertEqual(store.scanned.map(\.id), ["b"])
        XCTAssertEqual(store.candidates(.videos).map(\.id), ["b"], "the video left is offered again")
    }

    func testPicksMadeWhileGroupingRunsAreKept() async throws {
        func twin(_ id: String) -> Shot {
            var shot = makeShot(id)
            shot.screenshot = false
            shot.features = ShotFeatures(printData: ShotFeatures.encode([1, 0]), printRevision: "test")
            return shot
        }
        let store = try store(with: [twin("a"), twin("b"), screenshot("s", day: 1)])
        // Grouping starts on launch, since the groups were never built from this scan.
        XCTAssertTrue(store.groups.isEmpty)
        store.clear(["s"], in: .screenshots)
        for _ in 0..<200 where store.pendingGroups.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(store.pendingGroups.count, 1)
        XCTAssertEqual(store.queuedGroups.map(\.id), ["cleanup-screenshots"])
    }

    func testPauseDoesNothingWithoutAScan() {
        let store = LibraryStore(directory: directory)
        store.pauseScan()
        XCTAssertFalse(store.pausing)
        XCTAssertNil(store.activity)
    }

    // MARK: Saved state

    func testOlderSavedLibrariesStillLoad() throws {
        let old = #"{"groups":[],"journal":[]}"#
        XCTAssertEqual(try JSONDecoder().decode(SavedLibrary.self, from: Data(old.utf8)).keptInCleanup, [])
        let saved = SavedLibrary(groups: [], keptInCleanup: ["x"])
        let decoded = try JSONDecoder().decode(SavedLibrary.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(decoded.keptInCleanup, ["x"])
        let paused = try JSONDecoder().decode(
            SavedLibrary.self, from: JSONEncoder().encode(SavedLibrary(groups: [], unscanned: 2_140)))
        XCTAssertEqual(paused.unscanned, 2_140)
        XCTAssertNil(try JSONDecoder().decode(SavedLibrary.self, from: Data(old.utf8)).unscanned)
    }

    func testScreenshotsAreRecognisedFromPhotos() {
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g", ["a", "b"])]
        XCTAssertEqual(store.apply(["a": PhotoSizes.Details(favorite: false, screenshot: true)]), ["a"])
        XCTAssertEqual(store.groups[0].shots[0].screenshot, true)
    }

    func testVideoLabelsReadWell() {
        let shot = video("v", bytes: 240_000_000)
        XCTAssertEqual(CleanupView.badge(shot), "0:30 · 240 MB")
        XCTAssertTrue(CleanupView.label(shot, kind: .videos).hasPrefix("Video, 30 seconds, 240 MB"))
        XCTAssertNil(CleanupView.badge(makeShot("photo")))
    }

    func testABlurryOrDarkPhotoSaysWhyItIsSuggested() {
        func shot(sharpness: Double, exposure: Double) -> Shot {
            var shot = makeShot("p")
            shot.features = ShotFeatures(
                quality: QualitySignals(sharpness: sharpness, exposure: exposure, aesthetics: -0.9))
            return shot
        }
        XCTAssertEqual(LowQuality.reason(shot(sharpness: 1, exposure: 0.8)), "Very blurry")
        XCTAssertEqual(LowQuality.reason(shot(sharpness: 9, exposure: 0.01)), "Very dark")
        XCTAssertEqual(LowQuality.reason(shot(sharpness: 1, exposure: 0.01)), "Blurry and dark")
        XCTAssertNil(LowQuality.reason(shot(sharpness: 9, exposure: 0.8)))
        // The date follows the reason.
        XCTAssertTrue(
            CleanupView.label(shot(sharpness: 1, exposure: 0.8), kind: .lowQuality).hasPrefix("Photo, very blurry, "))
    }

    func testThePreviewSaysWhereItIsAmongSeveral() {
        XCTAssertNil(CleanupPreviewRequest.position(0, of: 1))
        XCTAssertEqual(CleanupPreviewRequest.position(1, of: 5), "2 of 5")
    }
}
