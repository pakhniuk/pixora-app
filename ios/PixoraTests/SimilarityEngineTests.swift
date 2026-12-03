import XCTest

@testable import Pixora

/// A shot with a synthetic feature print, so grouping runs without Vision or Photos.
private func shot(
    _ id: String, at seconds: TimeInterval, vector: [Float], burst: String? = nil,
    place: ShotFeatures.Location? = nil, aspect: Double = 1
) -> Shot {
    Shot(
        id: id, assetIdentifier: "asset-\(id)", label: id, created: Date(timeIntervalSince1970: seconds),
        modified: Date(timeIntervalSince1970: 1),
        signature: PhotoSignature(hash: 0, colors: [], aspect: aspect, sharpness: 1), demoImage: nil,
        features: ShotFeatures(
            printData: ShotFeatures.encode(vector), printRevision: "test", burstID: burst, location: place))
}

/// A unit vector whose Vision distance (squared Euclidean) from `[1, 0]` is exactly `distance`.
private func vector(_ distance: Float) -> [Float] {
    let angle = 2 * asin(distance.squareRoot() / 2)
    return [cos(angle), sin(angle)]
}

final class SimilarityEngineTests: XCTestCase {
    private func ids(_ clusters: [[Shot]]) -> [[String]] { clusters.map { $0.map(\.id) } }

    func testEachLevelGroupsOnlyWithinItsDistance() {
        let shots = [
            shot("a", at: 0, vector: vector(0)),
            shot("b", at: 1, vector: vector(0.02)),
            shot("c", at: 2, vector: vector(0.15)),
        ]
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .nearCopies)), [["a", "b"], ["c"]])
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .sameMoment)), [["a", "b", "c"]])
    }

    func testLooserLevelsNeverSplitAStricterGroup() {
        let shots = (0..<12).map { shot("s\($0)", at: Double($0), vector: vector(Float($0 % 6) * 0.05)) }
        var previous = SimilarityEngine.clusters(from: shots, level: .nearCopies)
        for level in SimilarityLevel.allCases.dropFirst() {
            let looser = SimilarityEngine.clusters(from: shots, level: level)
            for group in previous {
                XCTAssertTrue(
                    looser.contains { Set($0.map(\.id)).isSuperset(of: group.map(\.id)) },
                    "\(level) split \(group.map(\.id))")
            }
            previous = looser
        }
    }

    func testResultDoesNotDependOnInputOrder() {
        let shots = (0..<10).map { shot("s\($0)", at: Double($0), vector: vector(Float($0) * 0.03)) }
        let forward = ids(SimilarityEngine.clusters(from: shots, level: .verySimilar))
        let reversed = ids(SimilarityEngine.clusters(from: shots.reversed(), level: .verySimilar))
        XCTAssertEqual(forward, reversed)
    }

    func testDiameterLimitStopsChains() {
        // Each neighbour is close, but the ends are far apart.
        let shots = (0..<8).map { shot("s\($0)", at: Double($0), vector: vector(Float($0) * 0.03)) }
        let limits = SimilarityLevel.verySimilar.thresholds
        for group in SimilarityEngine.clusters(from: shots, level: .verySimilar) {
            for a in group {
                for b in group {
                    XCTAssertLessThanOrEqual(SimilarityEngine.distance(a, b), limits.distance * limits.diameter + 1e-6)
                }
            }
        }
    }

    func testTimeGapSplitsSessions() {
        let shots = [shot("a", at: 0, vector: vector(0)), shot("b", at: 120, vector: vector(0))]
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .verySimilar)), [["a"], ["b"]])
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .sameMoment)), [["a", "b"]])
    }

    func testDistantPlacesSplitSessions() {
        let kyiv = ShotFeatures.Location(latitude: 50.45, longitude: 30.52)
        let lviv = ShotFeatures.Location(latitude: 49.84, longitude: 24.03)
        let shots = [
            shot("a", at: 0, vector: vector(0), place: kyiv), shot("b", at: 1, vector: vector(0), place: lviv),
        ]
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .sameScene)), [["a"], ["b"]])
    }

    func testBurstFramesAlwaysShareAGroup() {
        let shots = [
            shot("a", at: 0, vector: vector(0), burst: "B"),
            shot("b", at: 1, vector: vector(1.5), burst: "B"),
        ]
        XCTAssertEqual(ids(SimilarityEngine.clusters(from: shots, level: .nearCopies)), [["a", "b"]])
    }

    func testOrientationDoesNotChangeFeaturePrintDistance() {
        let a = shot("a", at: 0, vector: vector(0))
        let b = shot("b", at: 1, vector: vector(0.03), aspect: 0.75)
        XCTAssertEqual(SimilarityEngine.distance(a, b), 0.03, accuracy: 1e-4)
    }

    func testOldSignatureMatchMapsToVerySimilar() {
        let a = Shot(
            id: "a", assetIdentifier: nil, label: "a", created: nil, modified: nil,
            signature: PhotoSignature(hash: 0, colors: [0], aspect: 1, sharpness: 1), demoImage: nil)
        let b = Shot(
            id: "b", assetIdentifier: nil, label: "b", created: nil, modified: nil,
            signature: PhotoSignature(hash: 0b1_1111_1111, colors: [0], aspect: 1, sharpness: 1), demoImage: nil)
        XCTAssertEqual(SimilarityEngine.distance(a, b), SimilarityLevel.verySimilar.thresholds.distance, accuracy: 1e-9)
    }

    func testFeaturePrintSurvivesSaving() throws {
        let original = shot("a", at: 0, vector: [0.25, -1.5, 3])
        let decoded = try JSONDecoder().decode(Shot.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded.features?.vector, [0.25, -1.5, 3])
    }

    func testShotsSavedBeforeFeaturesStillDecode() throws {
        let json = """
            {"id":"a","label":"a","signature":{"hash":0,"colors":[],"aspect":1,"sharpness":1}}
            """
        XCTAssertNil(try JSONDecoder().decode(Shot.self, from: Data(json.utf8)).features)
    }
}
