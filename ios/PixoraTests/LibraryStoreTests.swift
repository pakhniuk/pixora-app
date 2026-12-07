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

    func testStudioDemoHasFourDistinctCatFrames() throws {
        let store = makeStore()
        store.demo()
        let group = try XCTUnwrap(store.pendingGroups.first)
        XCTAssertEqual(group.title, "Studio cat")
        XCTAssertEqual(group.shots.count, 4)
        XCTAssertTrue(group.shots.allSatisfy { $0.assetIdentifier == nil })
        let pictures = try group.shots.map { shot in
            let name = try XCTUnwrap(shot.demoImage)
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "jpg"))
            return try Data(contentsOf: url)
        }
        XCTAssertEqual(Set(pictures).count, 4)
        XCTAssertEqual(group.kept, [group.bestID])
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

    private func writePreviews(_ ids: [String]) throws {
        for id in ids { try Data([0xFF]).write(to: directory.appendingPathComponent(id + ".jpg")) }
    }

    private func waitForAnalysis(_ store: LibraryStore) async {
        for _ in 0..<500 where store.analyzing { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(store.analyzing)
    }

    private func storeWithTwoGroups() throws -> LibraryStore {
        let store = makeStore()
        store.groups = [makeGroup("one", ["a", "b"]), makeGroup("two", ["c", "d"])]
        try writePreviews(["a", "b", "c", "d"])
        return store
    }

    func testOneFailedGroupDoesNotStopTheQueue() async throws {
        let store = try storeWithTwoGroups()
        StubURLProtocol.handler = { ids in
            ids.contains("a") ? StubURLProtocol.failure(502, "Bad gateway") : StubURLProtocol.success(bestShotID: "d")
        }
        store.analyze(backend: "https://stub.invalid")
        await waitForAnalysis(store)
        XCTAssertEqual(StubURLProtocol.requestCount, 2)
        XCTAssertEqual(store.failureCount, 1)
        XCTAssertNil(store.groups[0].ai)
        XCTAssertEqual(store.groups[1].ai?.bestShotId, "d")
        XCTAssertEqual(store.message?.contains("Bad gateway"), true)
    }

    func testAccessAndQuotaFailuresStopTheQueue() async throws {
        for status in [401, 403, 429, 503] {
            StubURLProtocol.requestCount = 0
            let store = try storeWithTwoGroups()
            StubURLProtocol.handler = { _ in StubURLProtocol.failure(status, "Stopped \(status)") }
            store.analyze(backend: "https://stub.invalid")
            await waitForAnalysis(store)
            XCTAssertEqual(StubURLProtocol.requestCount, 1, "status \(status)")
            XCTAssertEqual(store.failureCount, 1)
            XCTAssertEqual(store.message, "Stopped \(status)")
        }
    }

    func testServer413IsAPerGroupFailureWithAClearMessage() async throws {
        let store = try storeWithTwoGroups()
        StubURLProtocol.handler = { ids in
            ids.contains("a") ? StubURLProtocol.failure(413, "Nope") : StubURLProtocol.success(bestShotID: "c")
        }
        store.analyze(backend: "https://stub.invalid")
        await waitForAnalysis(store)
        XCTAssertEqual(store.failureCount, 1)
        XCTAssertEqual(store.groups[1].ai?.bestShotId, "c")
        XCTAssertEqual(store.message?.contains(AIClient.tooLargeMessage), true)
    }

    func testOversizedGroupsAreNeverUploaded() async throws {
        let client = AIClient(baseURL: URL(string: "https://stub.invalid")!, session: StubURLProtocol.session())
        let shots = (0..<30).map { makeShot("s\($0)") }
        for size in [1_600_000, 1_400_000] {  // One image over the limit, then the whole body over it.
            do {
                _ = try await client.compare(shots) { _ in Data(count: size) }
                XCTFail("Expected a size failure")
            } catch {
                XCTAssertEqual(error.localizedDescription, AIClient.tooLargeMessage)
                XCTAssertEqual((error as? AIRequestFailure)?.stopsQueue, false)
            }
        }
        XCTAssertEqual(StubURLProtocol.requestCount, 0)
    }

    func testScanNoticeSurvivesAnalysisStartAndFailure() async throws {
        let store = try storeWithTwoGroups()
        StubURLProtocol.handler = { _ in StubURLProtocol.failure(500, "Server broke") }
        store.message = "2 photos were skipped"
        store.analyze(backend: "https://stub.invalid", keepingMessage: true)
        XCTAssertEqual(store.message, "2 photos were skipped")
        await waitForAnalysis(store)
        XCTAssertEqual(store.message?.hasPrefix("2 photos were skipped"), true)
        XCTAssertEqual(store.message?.contains("Server broke"), true)
    }

    func testScanNoticeSurvivesAMissingServerAddress() {
        let store = makeStore()
        store.message = "2 photos were skipped"
        store.analyze(backend: "", keepingMessage: true)
        XCTAssertEqual(store.message?.hasPrefix("2 photos were skipped"), true)
        XCTAssertEqual(store.message?.contains("HTTPS AI server"), true)
    }

    private func storeWithJournal() throws -> LibraryStore {
        let group = makeGroup("real", ["a", "b"])
        let journal = PendingDeletion(groupID: "real", kept: ["a"], removed: ["b"])
        let saved = SavedLibrary(groups: [group], pending: journal)
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        return makeStore()
    }

    func testDemoCannotReplaceAPendingJournal() async throws {
        let store = try storeWithJournal()
        store.demo()
        XCTAssertFalse(store.pending.isEmpty)
        XCTAssertEqual(store.groups.map(\.id), ["real"])
        XCTAssertEqual(store.message?.contains("needs verification"), true)
        let reloaded = makeStore()
        XCTAssertEqual(reloaded.pending.first?.removed, ["b"])
    }

    func testDemoReplacesProgressWhenNoJournalIsPending() {
        let store = makeStore()
        store.groups = [makeGroup("real", ["a", "b"])]
        store.failureCount = 2
        XCTAssertTrue(store.hasRealProgress)
        store.demo()
        XCTAssertEqual(store.failureCount, 0)
        XCTAssertFalse(store.hasRealProgress)
        XCTAssertEqual(store.groups.count, 3)
    }

    func testPreviewFolderIsExcludedFromBackup() throws {
        _ = makeStore()
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testRecoveryRemovesOrphanedPreviewsAndClearsTheJournal() throws {
        let store = try storeWithJournal()
        try writePreviews(["a", "b", "unrelated"])
        store.resolvePending(present: ["a"])
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.groups[0].shots.map(\.id), ["a"])
        XCTAssertTrue(store.groups[0].reviewed)
        let file = { (id: String) in self.directory.appendingPathComponent(id + ".jpg").path }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file("a")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("b")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("unrelated")))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("library.json").path))
    }

    func testRecoveryMovesBestPickOffADeletedPhoto() throws {
        var group = makeGroup("real", ["a", "b"])
        group.bestID = "b"
        let journal = PendingDeletion(groupID: "real", kept: ["a"], removed: ["b"])
        let saved = SavedLibrary(groups: [group], pending: journal)
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = makeStore()
        store.resolvePending(present: ["a"])
        XCTAssertEqual(store.groups[0].bestID, "a")
    }

    func testToggleSavesLatestStateInBackground() async throws {
        let store = makeStore()
        store.groups = [makeGroup("pair", ["a", "b"])]
        let shot = store.groups[0].shots[1]
        for _ in 0..<21 { store.toggle(shot, in: "pair") }
        try await store.persist()
        let data = try Data(contentsOf: directory.appendingPathComponent("library.json"))
        let saved = try JSONDecoder().decode(SavedLibrary.self, from: data)
        XCTAssertEqual(saved.groups[0].kept, ["a", "b"])
    }

    func testJournalWriteIsOnDiskWhenItReturns() async throws {
        let writer = LibraryWriter(url: directory.appendingPathComponent("library.json"))
        let journal = PendingDeletion(groupID: "g", kept: ["a"], removed: ["b"])
        writer.enqueue(SavedLibrary(groups: [], pending: nil)) {}
        try await writer.writeNow(SavedLibrary(groups: [], pending: journal))
        let data = try Data(contentsOf: directory.appendingPathComponent("library.json"))
        XCTAssertEqual(try JSONDecoder().decode(SavedLibrary.self, from: data).journal.first?.groupID, "g")
    }

    func testAIClientLoadsImagesOffTheMainThread() async throws {
        StubURLProtocol.handler = { _ in StubURLProtocol.success(bestShotID: "a") }
        let client = AIClient(baseURL: URL(string: "https://stub.invalid")!, session: StubURLProtocol.session())
        let review = try await client.compare([makeShot("a"), makeShot("b")]) { _ in
            XCTAssertFalse(Thread.isMainThread)
            return Data([1])
        }
        XCTAssertEqual(review.bestShotId, "a")
    }

    func testDecodedPreviewIsCachedAndAMissingOneIsNot() async throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let jpeg = renderer.jpegData(withCompressionQuality: 0.8) { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
        try jpeg.write(to: directory.appendingPathComponent("a.jpg"))
        let previews = PreviewStore(directory: directory)
        let shot = makeShot("a")
        XCTAssertNil(previews.cachedImage(for: shot))
        let first = await previews.image(for: shot)
        XCTAssertTrue(previews.cachedImage(for: shot) === first)
        // A preview that cannot be read gives nothing, so views draw MissingPhoto instead of a
        // stretched system image.
        let missing = await previews.image(for: makeShot("missing"))
        XCTAssertNil(missing)
        XCTAssertNil(previews.cachedImage(for: makeShot("missing")))
    }

    func testCachedPreviewIsNotReusedAfterThePhotoIsEdited() async throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let jpeg = renderer.jpegData(withCompressionQuality: 0.8) { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }
        try jpeg.write(to: directory.appendingPathComponent("a.jpg"))
        let previews = PreviewStore(directory: directory)
        _ = await previews.image(for: makeShot("a"))
        XCTAssertNil(previews.cachedImage(for: makeShot("a", modified: Date(timeIntervalSince1970: 999))))
    }

    func testClusteringKeepsSimilarPhotosInTheCaptureWindow() {
        let clusters = PhotoGrouping.clusters(from: [
            makeShot("a", created: Date(timeIntervalSince1970: 0)),
            makeShot("b", created: Date(timeIntervalSince1970: 30)),
            makeShot("late", created: Date(timeIntervalSince1970: 5000)),
        ])
        XCTAssertEqual(clusters.map { $0.map(\.id) }, [["a", "b"], ["late"]])
    }

    func testSavedLonePhotoGroupIsNotPendingOrCurrent() {
        let store = makeStore()
        store.groups = [makeGroup("lone", ["x"]), makeGroup("pair", ["a", "b"])]
        XCTAssertEqual(store.pendingGroups.map(\.id), ["pair"])
        store.currentID = "lone"
        XCTAssertNil(store.current)
    }

    func testTheLastScanIsKeptAcrossLaunchesAndReadsPlainly() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let record = ScanRecord(date: now.addingTimeInterval(-30), items: 900, new: 0, skipped: 0)
        XCTAssertEqual(record.statusText(now: now), "Checked just now · nothing new")
        let found = ScanRecord(date: now.addingTimeInterval(-30), items: 900, new: 12, skipped: 3)
        XCTAssertEqual(found.statusText(now: now), "Checked just now · 12 new · 3 could not be read")
        // Saved with the library, and an older save without it still loads.
        let data = try JSONEncoder().encode(SavedLibrary(groups: [], lastScan: found))
        XCTAssertEqual(try JSONDecoder().decode(SavedLibrary.self, from: data).lastScan, found)
        let old = try JSONEncoder().encode(SavedLibrary(groups: []))
        XCTAssertNil(try JSONDecoder().decode(SavedLibrary.self, from: old).lastScan)
    }
}
