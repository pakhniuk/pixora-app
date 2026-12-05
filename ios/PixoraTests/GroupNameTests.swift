import XCTest

@testable import Pixora

final class GroupNameTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return calendar
    }()
    private let locale = Locale(identifier: "en_GB")
    // Saturday, 5 December 2026, 18:00 in Kyiv.
    private lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 18))!

    private func name(_ components: DateComponents) -> String {
        PhotoGroup.dateName(calendar.date(from: components)!, now: now, calendar: calendar, locale: locale)
    }

    func testRecentMomentsSayTodayOrYesterdayWithTheTime() {
        XCTAssertEqual(name(DateComponents(year: 2026, month: 12, day: 5, hour: 14, minute: 32)), "Today, 14:32")
        XCTAssertEqual(name(DateComponents(year: 2026, month: 12, day: 4, hour: 9, minute: 10)), "Yesterday, 09:10")
    }

    func testThisYearShowsTheDayAndOlderYearsTheYear() {
        XCTAssertEqual(name(DateComponents(year: 2026, month: 11, day: 28, hour: 12)), "Sat 28 Nov")
        XCTAssertEqual(name(DateComponents(year: 2024, month: 3, day: 12, hour: 12)), "12 Mar 2024")
    }

    func testNumberedGroupsAreNamedByTheirFirstPhoto() {
        let early = makeShot("a", created: Date(timeIntervalSince1970: 1_000_000))
        let late = makeShot("b", created: Date(timeIntervalSince1970: 2_000_000))
        var group = makeGroup("g", ["a", "b"])
        group.shots = [late, early]
        group.title = PhotoGroup.numberedTitle + "3"
        XCTAssertEqual(group.name, PhotoGroup.dateName(early.created!))
    }

    func testNamedGroupsKeepTheirTitle() {
        var group = makeGroup("g", ["a", "b"])
        group.title = "Studio cat"
        XCTAssertEqual(group.name, "Studio cat")
    }
}
