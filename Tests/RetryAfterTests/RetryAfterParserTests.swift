import Foundation
import XCTest
import RetryAfter

final class RetryAfterParserTests: XCTestCase {
    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    func testDeltaSecondsTrimsWhitespaceAndRejectsOverflow() {
        let now = date("2015-10-21T07:27:00Z")
        XCTAssertEqual(RetryAfterParser.parse("  12\t", now: now)?.seconds, 12)
        XCTAssertNil(RetryAfterParser.parse("-1", now: now))
        XCTAssertNil(RetryAfterParser.parse("9223372036854775808", now: now))
    }

    func testFieldValueTrimmingAppliesToHTTPDatesAndSourceIsReported() {
        let now = date("2015-10-21T07:27:00Z")
        XCTAssertEqual(
            RetryAfterParser.parse(" \tWed, 21 Oct 2015 07:28:00 GMT \t", now: now),
            RetryDelay(seconds: 60, source: .httpDate)
        )
        XCTAssertEqual(
            RetryAfterParser.parse("  12\t", now: now),
            RetryDelay(seconds: 12, source: .deltaSeconds)
        )
    }

    func testAllHTTPDateFormsUseInjectedClock() {
        let now = date("2015-10-21T07:27:00Z")
        let fields = [
            "Wed, 21 Oct 2015 07:28:00 GMT",
            "Wednesday, 21-Oct-15 07:28:00 GMT",
            "Wed Oct 21 07:28:00 2015"
        ]
        for field in fields {
            XCTAssertEqual(RetryAfterParser.parse(field, now: now)?.seconds, 60, field)
        }
    }

    func testASCTimePadsSingleDigitDayWithSpace() {
        // RFC 7231 asctime pads a one-digit day with a leading space: "Oct  5".
        let now = date("2015-10-05T07:27:00Z")
        XCTAssertEqual(
            RetryAfterParser.parse("Mon Oct  5 07:28:00 2015", now: now)?.seconds,
            60
        )
        XCTAssertEqual(
            RetryAfterParser.parse("Mon Oct 5 07:28:00 2015", now: now)?.seconds,
            60
        )
    }

    func testRFC850TwoDigitYearUsesInjectedClockPerRFC7231() {
        // RFC 7231 §7.1.1.1: a two-digit year more than 50 years in the future
        // maps to the most recent past year with the same last two digits.
        // Foundation's default window depends on the platform and wall clock,
        // so the injected `now` must decide the century.
        let now = date("2015-10-21T07:27:00Z")
        // "55" is 40 years ahead, so it means 2055 (not 1955).
        XCTAssertEqual(
            RetryAfterParser.parse("Thursday, 21-Oct-55 07:28:00 GMT", now: now),
            RetryDelay(
                seconds: date("2055-10-21T07:28:00Z").timeIntervalSince(now),
                source: .httpDate
            )
        )
        // Exactly 50 years ahead is not "more than 50", so "65" stays 2065.
        XCTAssertEqual(
            RetryAfterParser.parse("Wednesday, 21-Oct-65 07:28:00 GMT", now: now)?.seconds,
            date("2065-10-21T07:28:00Z").timeIntervalSince(now)
        )
        // "66" is 51 years ahead, so it maps to 1966, which is in the past.
        XCTAssertEqual(
            RetryAfterParser.parse("Friday, 21-Oct-66 07:28:00 GMT", now: now)?.seconds,
            0
        )
    }

    func testOnlyGMTIsAcceptedAsHTTPDateZone() {
        // RFC 7231 §7.1.1.1 fixes the HTTP-date zone to GMT. A zone abbreviation
        // such as PST would be honored by the formatter and silently shift the delay.
        let now = date("2015-10-21T07:27:00Z")
        let fields = [
            "Wed, 21 Oct 2015 07:28:00 PST",
            "Wednesday, 21-Oct-15 07:28:00 UTC"
        ]
        for field in fields {
            XCTAssertNil(RetryAfterParser.parse(field, now: now), field)
        }
    }

    func testPastDateClampsToZeroAndMalformedDateIsRejected() {
        let now = date("2015-10-21T07:29:00Z")
        XCTAssertEqual(
            RetryAfterParser.parse("Wed, 21 Oct 2015 07:28:00 GMT", now: now)?.seconds,
            0
        )
        XCTAssertNil(RetryAfterParser.parse("not a date", now: now))
    }
}
