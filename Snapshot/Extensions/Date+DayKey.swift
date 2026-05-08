import Foundation

extension Date {

    /// Calendar day this date falls on, formatted YYYY-MM-DD in the supplied calendar's timezone.
    /// Used as the partition key for the local "today" filter and for on-disk directory layout.
    func dayKey(calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: self)
        let year  = components.year ?? 0
        let month = components.month ?? 0
        let day   = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// True iff `self` falls on the same calendar day as `other` in the supplied calendar.
    func isSameDay(as other: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(self, inSameDayAs: other)
    }
}
