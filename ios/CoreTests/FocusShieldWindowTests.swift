import XCTest
@testable import DeepCore

final class FocusShieldWindowTests: XCTestCase {
    private let task = FocusTask(id: "read", title: "Read", day: nil, minutes: 25, steps: [], done: false)

    func testShortBlockEndsAtActualDeadlineAcrossMidnight() throws {
        let beforeMidnight = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-06T23:59:40Z"))
        let now = beforeMidnight.addingTimeInterval(0.25)
        let focus = ActiveFocus(task: task, minutes: 1, now: now)
        let window = try XCTUnwrap(FocusShieldWindow(focus, at: now))
        let start = try XCTUnwrap(window.start.date)
        let end = try XCTUnwrap(window.end.date)
        XCTAssertLessThanOrEqual(start, now)
        XCTAssertGreaterThanOrEqual(end.timeIntervalSince(start), 15 * 60)
        XCTAssertEqual(window.deadline, now.addingTimeInterval(60))
        XCTAssertEqual(end, beforeMidnight.addingTimeInterval(61))
        XCTAssertEqual(window.end.day, 7)
    }

    func testRestoreLongRunningSessionKeepsOriginalDeadline() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let focus = ActiveFocus(task: task, minutes: 720, now: now)
        let later = now.addingTimeInterval(2 * 3600)
        let window = try XCTUnwrap(FocusShieldWindow(focus, at: later))
        XCTAssertEqual(window.start.date, later)
        XCTAssertEqual(window.end.date, now.addingTimeInterval(12 * 3600))
        let lastSecond = window.deadline.addingTimeInterval(-0.1)
        XCTAssertEqual(FocusShieldWindow(focus, at: lastSecond)?.end, window.end)
        XCTAssertNil(FocusShieldWindow(focus, at: window.deadline))
    }

    func testOnlyRunningClockProducesAShieldWindow() {
        let now = Date()
        var focus = ActiveFocus(task: task, now: now)
        XCTAssertNil(FocusShieldWindow(nil, at: now))
        focus.clock = .paused(remaining: 2)
        XCTAssertNil(FocusShieldWindow(focus, at: now))
        focus.clock = .running(until: now.addingTimeInterval(2))
        XCTAssertNotNil(FocusShieldWindow(focus, at: now))
        focus.clock = .finished(at: now, remaining: 2)
        XCTAssertNil(FocusShieldWindow(focus, at: now))
    }
}
