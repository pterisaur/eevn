import XCTest
@testable import PaceCore

final class HolidayICSTests: XCTestCase {
    func testICSAllDayEventsWithExclusiveEndAndFilter() {
        let ics = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        DTSTART;VALUE=DATE:20261221\r
        DTEND;VALUE=DATE:20261224\r
        SUMMARY:No work\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART;VALUE=DATE:20261230\r
        SUMMARY:Dentist\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        DTSTART:20261215T150000Z\r
        DTEND:20261215T160000Z\r
        SUMMARY:No work standup\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        XCTAssertEqual(ICSImport.days(from: ics), ["2026-12-21", "2026-12-22", "2026-12-23", "2026-12-30"])
        XCTAssertEqual(ICSImport.days(from: ics, matching: "no work"), ["2026-12-21", "2026-12-22", "2026-12-23"])
    }

    func testDatesRange() {
        XCTAssertEqual(WorkCalendar.dates(from: "2026-12-30", through: "2027-01-02"),
                       ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"])
    }
}
