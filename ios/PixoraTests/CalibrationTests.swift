import XCTest

@testable import Pixora

private func shot(_ id: String, at seconds: TimeInterval, distance: Float) -> Shot {
    let angle = 2 * asin(distance.squareRoot() / 2)
    return Shot(
        id: id, assetIdentifier: "asset-\(id)", label: id, created: Date(timeIntervalSince1970: seconds),
        modified: nil, signature: PhotoSignature(hash: 0, colors: [], aspect: 1, sharpness: 1), demoImage: nil,
        features: ShotFeatures(printData: ShotFeatures.encode([cos(angle), sin(angle)])))
}

final class CalibrationTests: XCTestCase {
    func testPairsAreAnyTwoPhotosWithinFifteenMinutes() {
        let shots = [
            shot("a", at: 0, distance: 0), shot("b", at: 5, distance: 0.1), shot("c", at: 600, distance: 0.7),
            shot("d", at: 5000, distance: 0),
        ]
        let pairs = Calibration.pairs(from: shots)
        XCTAssertEqual(
            Set(pairs.map { $0.first.id + $0.second.id }), ["ab", "ac", "bc"])
        let ab = pairs.first { $0.first.id == "a" && $0.second.id == "b" }!
        XCTAssertEqual(ab.distance, 0.1, accuracy: 1e-4)
        XCTAssertEqual(ab.gap, 5)
    }

    func testEarlierRoundsAreNotAskedAgain() {
        let shots = [shot("a", at: 0, distance: 0), shot("b", at: 5, distance: 0.1)]
        let first = Calibration.pairs(from: shots)
        XCTAssertTrue(Calibration.pairs(from: shots, excluding: Set(first.map(\.id))).isEmpty)
    }

    func testEachBandIsCappedAndOrderIsStable() {
        let shots = (0..<40).map { shot("s\($0)", at: Double($0) * 2, distance: 0) }
        let pairs = Calibration.pairs(from: shots)
        XCTAssertEqual(pairs.count, Calibration.bands[0].count)
        XCTAssertEqual(pairs.map(\.id), Calibration.pairs(from: shots.reversed()).map(\.id))
    }

    @MainActor func testLabelsSurviveReopening() throws {
        let directory = try makeTemporaryDirectory()
        let pair = Calibration.pairs(from: [shot("a", at: 0, distance: 0), shot("b", at: 1, distance: 0.1)])[0]
        let store = CalibrationStore(directory: directory)
        store.record(pair, likeness: .sameMoment, better: .second)
        let reopened = CalibrationStore(directory: directory)
        XCTAssertTrue(reopened.isLabeled(pair))
        XCTAssertEqual(reopened.labels.first?.better, .second)
        XCTAssertEqual(reopened.undoLast(), pair.id)
        XCTAssertFalse(CalibrationStore(directory: directory).isLabeled(pair))
    }

    @MainActor func testNewRoundKeepsOldAnswersAndSkipsTheirPairs() throws {
        let directory = try makeTemporaryDirectory()
        let pair = Calibration.pairs(from: [shot("a", at: 0, distance: 0), shot("b", at: 1, distance: 0.1)])[0]
        let store = CalibrationStore(directory: directory)
        store.record(pair, likeness: .verySimilar, better: .first)
        store.startNewRound()
        XCTAssertTrue(store.labels.isEmpty)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("calibration-labels-round1.json").path))
        XCTAssertEqual(CalibrationStore(directory: directory).earlier, [pair.id])
    }
}
