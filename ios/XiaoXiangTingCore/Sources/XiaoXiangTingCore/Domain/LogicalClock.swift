import Foundation

/// Handles XiaoXiangTing's 04:00 logical date rollover, YYYY-MM-DD date arithmetic,
/// daily qualification (>= 10 min), and consecutive streak calculations.
public enum LogicalClock: Sendable {
    public static let rolloverHour: Int = 4
    public static let qualificationThresholdMinutes: Double = 10.0

    private static let utcTimeZone = TimeZone(secondsFromGMT: 0)!
    private static let utcGregorian: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    /// Computes logical date `YYYY-MM-DD` using `dt - 4 hours` in the given time zone.
    /// Times between 00:00:00 and 03:59:59 belong to the previous calendar day.
    public static func logicalDate(
        from date: Date,
        timeZone: TimeZone = .current,
        rolloverHour: Int = LogicalClock.rolloverHour
    ) -> String {
        let shifted = date.addingTimeInterval(-TimeInterval(rolloverHour * 3600))
        return formatDate(shifted, timeZone: timeZone)
    }

    /// Parses an ISO-8601 timestamp string (preserving its embedded timezone offset such as `+08:00` or `Z`)
    /// and returns its 04:00-rolled-over logical date `YYYY-MM-DD`.
    public static func logicalDate(
        fromISO8601 isoString: String,
        rolloverHour: Int = LogicalClock.rolloverHour
    ) -> String? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let parsedDate = formatter.date(from: isoString) ?? {
            let basic = ISO8601DateFormatter()
            basic.formatOptions = [.withInternetDateTime]
            return basic.date(from: isoString)
        }()
        guard let date = parsedDate else { return nil }
        let tz = extractTimeZone(fromISO8601: isoString) ?? utcTimeZone
        return logicalDate(from: date, timeZone: tz, rolloverHour: rolloverHour)
    }

    /// Formats a Date as `YYYY-MM-DD` in the given time zone using the Gregorian calendar.
    public static func formatDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        let comps: DateComponents
        if timeZone.secondsFromGMT(for: date) == 0 && timeZone == utcTimeZone {
            comps = utcGregorian.dateComponents([.year, .month, .day], from: date)
        } else {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            comps = cal.dateComponents([.year, .month, .day], from: date)
        }
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Parses a `YYYY-MM-DD` string into a UTC noon Date (immune to DST shifts).
    public static func parseDate(_ yyyyMMdd: String) -> Date? {
        let parts = yyyyMMdd.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = utcGregorian
        comps.timeZone = utcTimeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        comps.minute = 0
        comps.second = 0
        return utcGregorian.date(from: comps)
    }

    /// Adds `days` (positive or negative) to a `YYYY-MM-DD` string.
    public static func addDays(_ days: Int, to yyyyMMdd: String) -> String {
        guard let base = parseDate(yyyyMMdd),
              let shifted = utcGregorian.date(byAdding: .day, value: days, to: base) else {
            return yyyyMMdd
        }
        return formatDate(shifted, timeZone: utcTimeZone)
    }

    /// Number of calendar days from `fromDate` to `toDate` (`toDate - fromDate`).
    public static func daysBetween(_ fromYYYYMMDD: String, and toYYYYMMDD: String) -> Int {
        guard let d1 = parseDate(fromYYYYMMDD), let d2 = parseDate(toYYYYMMDD) else {
            return 0
        }
        return Int(round(d2.timeIntervalSince(d1) / 86_400.0))
    }

    /// Extracts `YYYY-MM` from `YYYY-MM-DD` for monthly JSONL sharding.
    public static func yearMonth(from yyyyMMdd: String) -> String {
        String(yyyyMMdd.prefix(7))
    }

    /// Returns whether a day's audio + manual companion duration meets the >= 10 minute daily goal.
    public static func isQualified(audioSec: Int, manualMin: Int) -> Bool {
        let totalMinutes = Double(max(0, audioSec)) / 60.0 + Double(max(0, manualMin))
        return totalMinutes >= qualificationThresholdMinutes
    }

    /// Calculates consecutive qualified streak days ending at `todayLogicalDate`.
    /// When `requireToday` is false (default), if today is not yet qualified, counts the active streak ending yesterday.
    public static func streakDays(
        dailyStats: [DailyStats],
        asOf todayLogicalDate: String,
        requireToday: Bool = false
    ) -> Int {
        guard parseDate(todayLogicalDate) != nil else { return 0 }
        let qualifiedDates = Set(dailyStats.filter(\.qualified).map(\.logicalDate))
        var cursor: String
        if qualifiedDates.contains(todayLogicalDate) {
            cursor = todayLogicalDate
        } else if !requireToday {
            let yesterday = addDays(-1, to: todayLogicalDate)
            guard yesterday != todayLogicalDate, qualifiedDates.contains(yesterday) else { return 0 }
            cursor = yesterday
        } else {
            return 0
        }

        var streak = 0
        while qualifiedDates.contains(cursor) {
            streak += 1
            let prev = addDays(-1, to: cursor)
            guard prev != cursor else { break }
            cursor = prev
        }
        return streak
    }

    /// Returns 7 consecutive logical dates `[today-6, ..., today]` in ascending order.
    public static func last7Days(endingAt todayLogicalDate: String) -> [String] {
        (-6...0).map { addDays($0, to: todayLogicalDate) }
    }

    // MARK: - Private

    private static func extractTimeZone(fromISO8601 iso: String) -> TimeZone? {
        if iso.hasSuffix("Z") || iso.hasSuffix("z") {
            return TimeZone(secondsFromGMT: 0)
        }
        // Match trailing +HH:MM, -HH:MM, +HHMM, -HHMM
        guard let tIdx = iso.firstIndex(of: "T") ?? iso.firstIndex(of: "t") else {
            return nil
        }
        let timePart = String(iso[iso.index(after: tIdx)...])
        guard let signIdx = timePart.lastIndex(where: { $0 == "+" || $0 == "-" }) else {
            return nil
        }
        let sign: Int = timePart[signIdx] == "-" ? -1 : 1
        let offsetStr = String(timePart[timePart.index(after: signIdx)...]).replacingOccurrences(of: ":", with: "")
        guard offsetStr.count == 4,
              let hours = Int(offsetStr.prefix(2)),
              let minutes = Int(offsetStr.suffix(2)) else {
            return nil
        }
        return TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60))
    }
}
