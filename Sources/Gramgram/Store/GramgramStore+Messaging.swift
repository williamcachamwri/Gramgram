import Darwin
import Foundation
import ImageIO

/// Ultra-fast `@MainActor` POSIX `localtime_r` formatter caching `(shortTime, localDayKey)` per epoch minute.
/// Eliminates hundreds of Foundation ICU `FormatStyle` and `Calendar.isDate(_:inSameDayAs:)` allocations on `@MainActor`.
@MainActor
internal enum FastTimeFormatter {
    struct MinuteEntry {
        let shortTime: String
        let dayKey: Int32
    }

    private static var cache: [Int64: MinuteEntry] = [:]
    private static let uses12HourClock: Bool = {
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        return template.contains("a")
    }()

    static func entry(for date: Date) -> MinuteEntry {
        entry(unixSeconds: Int64(date.timeIntervalSince1970))
    }

    static func shortTime(for date: Date) -> String {
        entry(unixSeconds: Int64(date.timeIntervalSince1970)).shortTime
    }

    static func shortTime(unixSeconds: Int64) -> String {
        entry(unixSeconds: unixSeconds).shortTime
    }

    static func entry(unixSeconds: Int64) -> MinuteEntry {
        let minuteKey = unixSeconds / 60
        if let existing = cache[minuteKey] {
            return existing
        }
        var rawTime = time_t(unixSeconds)
        var localTm = tm()
        localtime_r(&rawTime, &localTm)

        let hour24 = Int(localTm.tm_hour)
        let minute = Int(localTm.tm_min)
        let minPadded = minute < 10 ? "0\(minute)" : "\(minute)"
        let formatted: String
        if uses12HourClock {
            let suffix = hour24 >= 12 ? "PM" : "AM"
            let hour12 = (hour24 % 12 == 0) ? 12 : (hour24 % 12)
            formatted = "\(hour12):\(minPadded) \(suffix)"
        } else {
            let hourPadded = hour24 < 10 ? "0\(hour24)" : "\(hour24)"
            formatted = "\(hourPadded):\(minPadded)"
        }
        let dayKey = Int32(localTm.tm_year) * 512 + Int32(localTm.tm_yday)
        let created = MinuteEntry(shortTime: formatted, dayKey: dayKey)
        if cache.count > 4_096 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[minuteKey] = created
        return created
    }
}

