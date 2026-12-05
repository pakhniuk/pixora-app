import XCTest

@testable import Pixora

private func shot(_ id: String, modified: TimeInterval?, print: [Float]? = [1, 2, 3]) -> Shot {
    Shot(
        id: id, assetIdentifier: "asset-\(id)", label: id, created: Date(timeIntervalSince1970: 10),
        modified: modified.map { Date(timeIntervalSinceReferenceDate: $0) },
        signature: PhotoSignature(hash: 42, colors: [1, 2], aspect: 1.5, sharpness: 3), demoImage: nil,
        features: ShotFeatures(
            printData: print.map(ShotFeatures.encode), printRevision: "r2", burstID: "B",
            quality: QualitySignals(sharpness: 6, exposure: 0.8, aesthetics: 0.3)))
}

final class ScanDatabaseTests: XCTestCase {
    func testShotsRoundTripWithTheirPrint() throws {
        let database = try ScanDatabase.inMemory()
        try database.save([shot("a", modified: 123.456789)])
        let stored = try XCTUnwrap(database.allShots().first)
        XCTAssertEqual(stored.features?.vector, [1, 2, 3])
        XCTAssertEqual(stored.features?.quality?.aesthetics, 0.3)
        XCTAssertEqual(stored.signature.hash, 42)
        XCTAssertEqual(stored.features?.burstID, "B")
    }

    func testEditDatesKeepFullPrecision() throws {
        // A shot is reused only when its edit date equals the Photos date exactly.
        let database = try ScanDatabase.inMemory()
        let modified = 786_543_210.123_456_7
        try database.save([shot("a", modified: modified), shot("b", modified: nil)])
        let dates = try database.editDates()
        XCTAssertEqual(dates["a"], .some(Date(timeIntervalSinceReferenceDate: modified).timeIntervalSinceReferenceDate))
        XCTAssertEqual(dates["b"], .some(nil))
    }

    func testSavingAgainReplacesTheShot() throws {
        let database = try ScanDatabase.inMemory()
        try database.save([shot("a", modified: 1)])
        try database.save([shot("a", modified: 2, print: [9])])
        XCTAssertEqual(database.count, 1)
        XCTAssertEqual(try database.allShots().first?.features?.vector, [9])
    }

    func testRemovingPhotosThatAreGone() throws {
        let database = try ScanDatabase.inMemory()
        try database.save([shot("a", modified: 1), shot("b", modified: 1), shot("c", modified: 1)])
        try database.remove(except: ["b"])
        XCTAssertEqual(try database.allShots().map(\.id), ["b"])
    }

    func testRemovingDeletedPhotosByID() throws {
        let database = try ScanDatabase.inMemory()
        try database.save([shot("a", modified: 1), shot("b", modified: 1), shot("c", modified: 1)])
        try database.remove(ids: ["a", "c", "unknown"])
        try database.remove(ids: [])
        XCTAssertEqual(try database.allShots().map(\.id), ["b"])
    }

    func testScreenshotsAndVideosKeepWhatTheyAre() throws {
        let database = try ScanDatabase.inMemory()
        var screen = shot("screen", modified: 1, print: nil)
        screen.screenshot = true
        var clip = shot("clip", modified: 1, print: nil)
        clip.duration = 12.5
        try database.save([screen, clip])
        let stored = Dictionary(uniqueKeysWithValues: try database.allShots().map { ($0.id, $0) })
        XCTAssertEqual(stored["screen"]?.screenshot, true)
        XCTAssertEqual(stored["clip"]?.duration, 12.5)
        XCTAssertEqual(stored["clip"]?.isVideo, true)
        XCTAssertEqual(stored["clip"]?.groupable, false)
    }

    @MainActor func testOldScanIndexIsImportedOnce() throws {
        let directory = try makeTemporaryDirectory()
        let legacy = directory.appendingPathComponent("scan-index.json")
        try JSONEncoder().encode(ScanIndex(shots: [shot("a", modified: 1), shot("b", modified: 2)])).write(to: legacy)
        let store = LibraryStore(directory: directory)
        XCTAssertEqual(Set(store.scanned.map(\.id)), ["a", "b"])
        XCTAssertEqual(store.scanned.first { $0.id == "a" }?.features?.vector, [1, 2, 3])
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(LibraryStore(directory: directory).scanned.count, 2)
    }

    @MainActor func testSavedReviewLeavesOutPrints() async throws {
        let directory = try makeTemporaryDirectory()
        let store = LibraryStore(directory: directory)
        store.groups = [
            PhotoGroup(
                id: "g", title: "g", shots: [shot("a", modified: 1), shot("b", modified: 1)], bestID: "a", kept: ["a"])
        ]
        try await store.persist()
        let saved = try JSONDecoder().decode(
            SavedLibrary.self, from: Data(contentsOf: directory.appendingPathComponent("library.json")))
        XCTAssertNil(saved.groups[0].shots[0].features?.printData)
        XCTAssertEqual(saved.groups[0].shots[0].features?.quality?.sharpness, 6)
    }

    @MainActor func testClearingForgetsScanAndGroupsButNotPhotos() async throws {
        let directory = try makeTemporaryDirectory()
        let legacy = directory.appendingPathComponent("scan-index.json")
        try JSONEncoder().encode(ScanIndex(shots: [shot("a", modified: 1), shot("b", modified: 1)])).write(to: legacy)
        let store = LibraryStore(directory: directory)
        store.groups = [makeGroup("g", ["a", "b"])]
        store.clearScan()
        XCTAssertTrue(store.scanned.isEmpty)
        XCTAssertTrue(store.groups.isEmpty)
        XCTAssertTrue(LibraryStore(directory: directory).scanned.isEmpty)
    }

    @MainActor func testClearingIsRefusedWhileADeletionNeedsVerifying() throws {
        let directory = try makeTemporaryDirectory()
        let saved = SavedLibrary(
            groups: [makeGroup("g", ["a", "b"])], pending: PendingDeletion(groupID: "g", kept: ["a"], removed: ["b"]))
        try JSONEncoder().encode(saved).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        store.clearScan()
        XCTAssertEqual(store.groups.count, 1)
        XCTAssertNotNil(store.message)
    }

    func testScanSummaryShowsSpeedAndWhereTheTimeWent() {
        let summary = ScanSummary(
            photos: 100, analysed: 40, skipped: 1, seconds: 20, fetchSeconds: 30, analysisSeconds: 10, inCloud: 3)
        XCTAssertEqual(
            summary.text,
            "Last scan: 100 photos, 40 analysed in 20s, 2.0 photos/s, reading 75%, analysis 25%, 3 from iCloud, 1 skipped"
        )
        XCTAssertEqual(summary.shortText, "Last scan: 100 photos in 20 seconds. 1 could not be read.")
    }

    @MainActor func testAddingPhotosAlwaysSaysWhatCameOfThem() {
        XCTAssertEqual(LibraryStore.addedMessage(added: 3, newGroups: 1), "Added 3 photos. 1 new group to review.")
        XCTAssertTrue(LibraryStore.addedMessage(added: 1, newGroups: 0).hasPrefix("Added 1 photo. None of them"))
    }
}
