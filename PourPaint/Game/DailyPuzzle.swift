import Foundation

/// MATCH 1 — Daily Painting: one new painting a day, the SAME for everyone.
///
/// The UTC calendar date is the seed: same date -> same level on every
/// device, with no server, no sign-in, and no stored level data. The level
/// is generated through the same certified-solvable path as the ladder
/// (PaintLevelGenerator), so a daily painting is always finishable.
///
/// A daily completion NEVER counts toward the normal ladder's stars: the
/// engine settles daily wins through RetentionStore, never through
/// ProgressStore.recordWin. See the STARS INVARIANT in Models.swift.
enum DailyPuzzle {
    static let utcTimeZone = TimeZone(secondsFromGMT: 0)!

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = utcTimeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// "2026-12-08" in UTC. The day boundary is midnight UTC for everyone.
    static func dateString(for date: Date) -> String { dayFormatter.string(from: date) }

    static func date(from string: String) -> Date? { dayFormatter.date(from: string) }

    /// yyyymmdd as a number, e.g. 20261208. The daily seed.
    static func dailySeed(for date: Date) -> UInt64 {
        UInt64(dateString(for: date).replacingOccurrences(of: "-", with: "")) ?? 0
    }

    /// The date `n` days before `date`, in UTC.
    static func date(daysAgo n: Int, from date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcTimeZone
        return calendar.date(byAdding: .day, value: -n, to: date) ?? date
    }

    static func isYesterday(_ dayString: String, relativeTo today: Date) -> Bool {
        guard let day = date(from: dayString) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utcTimeZone
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return false }
        return dateString(for: next) == dateString(for: today)
    }

    /// "Tue, Dec 8" for headers. Device locale, UTC date.
    static func displayDate(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = utcTimeZone
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }

    /// "Dec 8" — short form for tight labels like the home daily card,
    /// where the long form truncated ("Wednesday, Dec 9 · 0-day…").
    static func shortDisplayDate(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = utcTimeZone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}
