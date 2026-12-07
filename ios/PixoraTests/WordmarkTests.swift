import XCTest

@testable import Pixora

/// The tile wordmark: every letter must line up on the same grid, or the logo looks broken.
final class WordmarkTests: XCTestCase {
    func testEveryLetterIsSixRowsOfEqualWidth() {
        for letter in StudioWordmark.letters {
            XCTAssertEqual(letter.count, 6)
            XCTAssertEqual(Set(letter.map(\.count)).count, 1, "\(letter)")
            XCTAssertTrue(letter.joined().allSatisfy { $0 == "1" || $0 == "." })
        }
    }

    func testTheWordIsSixLettersWithOneEmptyColumnBetween() {
        XCTAssertEqual(StudioWordmark.letters.count, 6)
        XCTAssertEqual(StudioWordmark.columns, 26)
        let lastColumn = StudioWordmark.cells.map(\.column).max()
        XCTAssertEqual(lastColumn, StudioWordmark.columns - 1)
        XCTAssertEqual(StudioWordmark.cells.map(\.row).max(), 5)
    }
}
