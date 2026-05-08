import XCTest
@testable import Snapshot

final class DateDayKeyTests: XCTestCase {

    private func calendar(timezone: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timezone) ?? TimeZone(identifier: "UTC")!
        return cal
    }

    func testDayKeyFormatsAsYYYYMMDD() {
        let cal = calendar(timezone: "UTC")
        let date = DateComponents(calendar: cal, year: 2026, month: 5, day: 7,
                                  hour: 12, minute: 0).date!
        XCTAssertEqual(date.dayKey(calendar: cal), "2026-05-07")
    }

    func testDayKeyRespectsCalendarTimezone() {
        // 03:30 UTC is the previous day in Los Angeles.
        let utc = calendar(timezone: "UTC")
        let la  = calendar(timezone: "America/Los_Angeles")
        let date = DateComponents(calendar: utc, year: 2026, month: 5, day: 8,
                                  hour: 3, minute: 30).date!
        XCTAssertEqual(date.dayKey(calendar: utc), "2026-05-08")
        XCTAssertEqual(date.dayKey(calendar: la),  "2026-05-07")
    }

    func testIsSameDay() {
        let cal = calendar(timezone: "UTC")
        let morning = DateComponents(calendar: cal, year: 2026, month: 5, day: 7, hour: 6).date!
        let evening = DateComponents(calendar: cal, year: 2026, month: 5, day: 7, hour: 23).date!
        let nextDay = DateComponents(calendar: cal, year: 2026, month: 5, day: 8, hour: 0, minute: 1).date!
        XCTAssertTrue(morning.isSameDay(as: evening, calendar: cal))
        XCTAssertFalse(evening.isSameDay(as: nextDay, calendar: cal))
    }
}
