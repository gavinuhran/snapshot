import XCTest
@testable import Snapshot

final class DailyRolloverEngineTests: XCTestCase {

    private let engine = DailyRolloverEngine()

    private func calendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private func makeItem(dayKey: String,
                          status: UploadStatus,
                          kind: MediaKind = .photo) -> MediaItem {
        MediaItem(kind: kind,
                  capturedAt: Date(),
                  dayKey: dayKey,
                  fileName: "f.jpg",
                  status: status)
    }

    func testKeepsTodaysItemsRegardlessOfStatus() {
        let cal = calendar()
        let today = DateComponents(calendar: cal, year: 2026, month: 5, day: 7,
                                   hour: 12).date!

        let items = [
            makeItem(dayKey: "2026-05-07", status: .pending),
            makeItem(dayKey: "2026-05-07", status: .uploaded(googleMediaItemID: "abc")),
            makeItem(dayKey: "2026-05-07", status: .failed(message: "x")),
        ]

        let plan = engine.evaluate(items: items, now: today, calendar: cal)
        XCTAssertTrue(plan.purgeIDs.isEmpty)
        XCTAssertTrue(plan.skippedPendingIDs.isEmpty)
    }

    func testPurgesOnlyUploadedItemsFromPriorDays() {
        let cal = calendar()
        let now = DateComponents(calendar: cal, year: 2026, month: 5, day: 8,
                                 hour: 1).date!

        let uploadedYesterday = makeItem(dayKey: "2026-05-07",
                                         status: .uploaded(googleMediaItemID: "g1"))
        let pendingYesterday  = makeItem(dayKey: "2026-05-07", status: .pending)
        let failedYesterday   = makeItem(dayKey: "2026-05-07",
                                         status: .failed(message: "boom"))
        let todayPhoto        = makeItem(dayKey: "2026-05-08", status: .pending)

        let plan = engine.evaluate(items: [uploadedYesterday, pendingYesterday,
                                           failedYesterday, todayPhoto],
                                   now: now, calendar: cal)

        XCTAssertEqual(plan.purgeIDs, [uploadedYesterday.id])
        XCTAssertEqual(Set(plan.skippedPendingIDs),
                       Set([pendingYesterday.id, failedYesterday.id]))
    }

    func testNoOpWhenStoreIsEmpty() {
        let plan = engine.evaluate(items: [], now: Date())
        XCTAssertEqual(plan, DailyRolloverEngine.Plan(purgeIDs: [],
                                                     skippedPendingIDs: []))
    }
}
