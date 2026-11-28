import XCTest
@testable import Taurine

final class CommandTests: XCTestCase {
    func testLengths() {
        XCTAssertEqual(Length("90"), .seconds(90 * 60))
        XCTAssertEqual(Length("45m"), .minutes(45))
        XCTAssertEqual(Length("2h"), .hours(2))
        XCTAssertEqual(Length("1h30m"), .seconds(5400))
        XCTAssertEqual(Length("1h30"), .seconds(5400))
        XCTAssertEqual(Length("1.5h"), .seconds(5400))
        XCTAssertEqual(Length("1 h 30 m"), .seconds(5400))
        XCTAssertEqual(Length("45s"), .seconds(45))
        XCTAssertEqual(Length("1d"), .hours(24))
        XCTAssertEqual(Length("forever"), .forever)
        XCTAssertEqual(Length("Forever"), .forever)
        for bad in ["", "0", "-5", "abc", "2x", "1m1m", "h", "30m2", "1.2.3h"] {
            XCTAssertNil(Length(bad), bad)
        }
    }

    func testTinyLengthsAreRefused() {
        XCTAssertNil(Length("0.001"), "rounds to no time at all")
        XCTAssertNil(Length("0.4s"))
        XCTAssertEqual(Length("0.02"), .seconds(1))
        XCTAssertEqual(Length("1s"), .seconds(1))
    }

    func testLengthTextParsesBack() {
        for length in Preferences.lengths + [.seconds(5400), .seconds(45), .seconds(3661)] {
            XCTAssertEqual(Length(length.text), length, length.text)
        }
        XCTAssertEqual(Length.hours(1).label, "1 hour")
        XCTAssertEqual(Length.seconds(5400).label, "1 h 30 min")
        XCTAssertEqual(Length.minutes(15).label, "15 min")
    }

    func testClockTimes() {
        XCTAssertEqual(ClockTime("18:30"), ClockTime(hour: 18, minute: 30))
        XCTAssertEqual(ClockTime("1830"), ClockTime(hour: 18, minute: 30))
        XCTAssertEqual(ClockTime("6pm"), ClockTime(hour: 18, minute: 0))
        XCTAssertEqual(ClockTime("6:30 PM"), ClockTime(hour: 18, minute: 30))
        XCTAssertEqual(ClockTime("12am"), ClockTime(hour: 0, minute: 0))
        XCTAssertEqual(ClockTime("12pm"), ClockTime(hour: 12, minute: 0))
        XCTAssertEqual(ClockTime("9"), ClockTime(hour: 9, minute: 0))
        XCTAssertEqual(ClockTime("noon"), ClockTime(hour: 12, minute: 0))
        for bad in ["25:00", "13pm", "18:5", "18:60", "abc", "", "0pm"] {
            XCTAssertNil(ClockTime(bad), bad)
        }
    }

    func testClockTimeNext() {
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 14, minute: 0))!
        let later = ClockTime(hour: 18, minute: 0).next(after: now, calendar: calendar)
        XCTAssertEqual(later.timeIntervalSince(now), 4 * 3600)
        let tomorrow = ClockTime(hour: 9, minute: 0).next(after: now, calendar: calendar)
        XCTAssertEqual(tomorrow.timeIntervalSince(now), 19 * 3600)
        // The same minute counts as tomorrow, not now
        XCTAssertEqual(ClockTime(hour: 14, minute: 0).next(after: now, calendar: calendar).timeIntervalSince(now), 24 * 3600)
    }

    func testURLsRoundTrip() {
        let commands: [Command] = [.on(nil), .on(.forever), .on(.hours(2)), .on(.seconds(5400)), .until(hour: 18, minute: 5),
                                   .off, .toggle, .hold(pid: 123, label: "make release"), .release(pid: 123)]
        for command in commands {
            XCTAssertEqual(Command(url: command.url), command, command.url.absoluteString)
        }
    }

    func testURLForms() {
        XCTAssertEqual(Command(url: URL(string: "taurine://on?minutes=30")!), .on(.minutes(30)))
        XCTAssertEqual(Command(url: URL(string: "taurine://on?for=1h")!), .on(.hours(1)))
        XCTAssertEqual(Command(url: URL(string: "taurine://forever")!), .on(.forever))
        XCTAssertEqual(Command(url: URL(string: "taurine://on?until=6pm")!), .until(hour: 18, minute: 0))
        XCTAssertEqual(Command(url: URL(string: "taurine:off")!), .off)
        XCTAssertEqual(Command(url: URL(string: "TAURINE://Toggle")!), .toggle)
        XCTAssertNil(Command(url: URL(string: "taurine://on?for=soon")!))
        XCTAssertNil(Command(url: URL(string: "taurine://explode")!))
        XCTAssertNil(Command(url: URL(string: "taurine://hold?pid=-1")!))
        XCTAssertNil(Command(url: URL(string: "https://on")!))
    }

    func testStatusFileRoundTrip() throws {
        let status = StatusFile(awake: true, until: Date(timeIntervalSince1970: 1_800_000_000), forever: false,
                                reasons: ["Timer", "claude is working"], pausedForBattery: false,
                                updated: Date(timeIntervalSince1970: 1_799_999_000))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(StatusFile.self, from: encoder.encode(status)), status)
    }
}
