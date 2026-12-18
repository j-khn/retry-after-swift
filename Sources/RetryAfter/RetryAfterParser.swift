import Foundation

public enum RetryAfterSource: String, Sendable, Equatable {
    case deltaSeconds
    case httpDate
}

public struct RetryDelay: Sendable, Equatable {
    public let seconds: TimeInterval
    public let source: RetryAfterSource

    public init(seconds: TimeInterval, source: RetryAfterSource) {
        self.seconds = seconds
        self.source = source
    }
}

public enum RetryAfterParser {
    /// Parses one Retry-After field value. Pass the current wall clock
    /// explicitly in tests so date-based values are deterministic.
    public static func parse(_ field: String, now: Date = Date()) -> RetryDelay? {
        let value = field.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        guard !value.isEmpty else { return nil }

        let bytes = Array(value.utf8)
        if bytes.allSatisfy({ $0 >= 48 && $0 <= 57 }) {
            var seconds: Int64 = 0
            for byte in bytes {
                let digit = Int64(byte - 48)
                guard seconds <= (Int64.max - digit) / 10 else { return nil }
                seconds = seconds * 10 + digit
            }
            return RetryDelay(seconds: TimeInterval(seconds), source: .deltaSeconds)
        }

        guard let date = parseHTTPDate(value, now: now) else { return nil }
        return RetryDelay(seconds: max(0, date.timeIntervalSince(now)), source: .httpDate)
    }

    private static func parseHTTPDate(_ value: String, now: Date) -> Date? {
        // RFC 7231 §7.1.1.1 allows only the GMT zone. A literal match rejects
        // other abbreviations (PST, UTC) that a `zzz` token would silently honor.
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
            "EEEE, dd-MMM-yy HH:mm:ss 'GMT'",
            "EEE MMM d HH:mm:ss yyyy"
        ]

        // RFC 7231 §7.1.1.1: a two-digit year more than 50 years after `now`
        // maps to the most recent past year with the same last two digits.
        // Foundation's default window depends on the platform and wall clock,
        // so set it from the injected clock: a window starting 49 years before
        // `now` covers exactly [now - 49, now + 51) by year.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let twoDigitYearStart = calendar.date(byAdding: .year, value: -49, to: now) ?? now

        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.isLenient = false
            formatter.twoDigitStartDate = twoDigitYearStart
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return date
            }
        }
        return nil
    }
}
