import XCTest

@testable import Pixora

@MainActor final class MotionTests: XCTestCase {
    func testNothingFliesBeforeTheTrayIsOnScreen() {
        let deck = FlightDeck()
        deck.launch([(shot: makeShot("a"), from: CGRect(x: 0, y: 0, width: 60, height: 60))])
        XCTAssertTrue(deck.flights.isEmpty)
    }

    func testOnlyPhotosWithAKnownPlaceFlyAndEachStartsALittleLater() {
        let deck = FlightDeck()
        deck.tray = CGRect(x: 300, y: 40, width: 44, height: 44)
        deck.launch([
            (shot: makeShot("a"), from: CGRect(x: 10, y: 400, width: 60, height: 60)),
            (shot: makeShot("b"), from: .zero),
            (shot: makeShot("c"), from: CGRect(x: 80, y: 400, width: 60, height: 60)),
        ])
        XCTAssertEqual(deck.flights.map(\.shot.id), ["a", "c"])
        XCTAssertEqual(deck.flights.map(\.delay), [0, FlightDeck.stagger])
    }

    func testFlightsAreGoneOnceTheyLand() async throws {
        let deck = FlightDeck()
        deck.tray = CGRect(x: 300, y: 40, width: 44, height: 44)
        deck.launch([(shot: makeShot("a"), from: CGRect(x: 10, y: 400, width: 60, height: 60))])
        XCTAssertEqual(deck.flights.count, 1)
        try await Task.sleep(for: .seconds(FlightDeck.duration + FlightDeck.stagger + 0.3))
        XCTAssertTrue(deck.flights.isEmpty)
    }
}
