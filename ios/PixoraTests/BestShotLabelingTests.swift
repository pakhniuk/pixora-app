import XCTest

@testable import Pixora

final class BestShotLabelingTests: XCTestCase {
    private func shot(_ id: String) -> Shot {
        Shot(
            id: id, assetIdentifier: "asset-\(id)", label: id, created: nil, modified: nil,
            signature: PhotoSignature(hash: 0, colors: [0, 0, 0], aspect: 1, sharpness: 0), demoImage: nil)
    }

    private func pairs(_ count: Int) -> [ChoicePair] {
        (0..<count).map { ChoicePair(id: stableID("pair\($0)"), firstID: "a\($0)", secondID: "b\($0)") }
    }

    func testEachGroupGivesOnePairWithItsCurrentPick() {
        let groups = (0..<50).map { index in
            PhotoGroup(
                id: "g\(index)", title: "", shots: [shot("x\(index)"), shot("y\(index)"), shot("z\(index)")],
                bestID: "y\(index)", kept: ["y\(index)"])
        }
        let chosen = BestShotRound.pairs(from: groups)
        XCTAssertEqual(chosen.count, BestShotRound.size)
        XCTAssertEqual(Set(chosen.map(\.id)).count, chosen.count)
        for pair in chosen {
            let index = pair.firstID.dropFirst()
            XCTAssertTrue([pair.firstID, pair.secondID].contains("y\(index)"))
        }
        XCTAssertEqual(chosen, BestShotRound.pairs(from: groups.reversed()))
    }

    func testEveryPairIsShownBothWaysRoundInConsecutivePasses() {
        let list = pairs(10)
        let first = Dictionary(uniqueKeysWithValues: BestShotRound.order(list, pass: 1).map { ($0.pair.id, $0.topID) })
        let second = Dictionary(uniqueKeysWithValues: BestShotRound.order(list, pass: 2).map { ($0.pair.id, $0.topID) })
        for pair in list { XCTAssertNotEqual(first[pair.id], second[pair.id]) }
        XCTAssertNotEqual(
            BestShotRound.order(list, pass: 1).map(\.pair.id), BestShotRound.order(list, pass: 2).map(\.pair.id))
    }

    @MainActor func testAnswersMoveThroughPassesAndUndo() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BestShotStore(directory: directory)
        store.start(pairs(3))
        for _ in 0..<3 { store.record(.top) }
        XCTAssertEqual(store.pass, 2)
        XCTAssertEqual(store.position, 0)
        store.record(.bottom)
        XCTAssertEqual(store.labels.last?.pass, 2)
        store.undo()
        XCTAssertEqual(store.labels.count, 3)

        let reopened = BestShotStore(directory: directory)
        XCTAssertEqual(reopened.labels, store.labels)
        XCTAssertEqual(reopened.pass, 2)
        reopened.start(pairs(2))
        XCTAssertTrue(reopened.labels.isEmpty)
    }
}
