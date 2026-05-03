//
//  DateMath.swift
//  Orbion
//

import Foundation

enum DateMath {
    /// Monday 00:00 UTC for the week containing `date`.
    static func startOfWeekUTC(_ date: Date = .now) -> Date {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return cal.date(from: comps) ?? date
    }

    /// Sunday 23:59:59 UTC for the week containing `date`.
    static func endOfWeekUTC(_ date: Date = .now) -> Date {
        let start = startOfWeekUTC(date)
        return start.addingTimeInterval(7 * 86_400 - 1)
    }

    static func addDays(_ date: Date, _ days: Int) -> Date {
        date.addingTimeInterval(TimeInterval(days) * 86_400)
    }

    /// Whole-day difference between two dates (truncating).
    static func daysBetween(_ a: Date, _ b: Date) -> Int {
        Int((b.timeIntervalSince(a)) / 86_400)
    }

    /// `yyyy-MM-dd` for a date in UTC.
    static func isoDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: date)
    }
}
