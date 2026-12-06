import XCTest
@testable import DeepCore

final class FocusShieldWindowTests: XCTestCase {
    private let task = FocusTask(id: "read", title: "Read", day: nil, minutes: 25, steps: [], done: false)

    func testColdAuthorizationRefreshRequiresAPreviouslyConfiguredRunningBlock() {
        var recovery = FocusAccessRecovery()
        for enabled in [false, true] {
            for selected in [false, true] {
                for running in [false, true] {
                    for undetermined in [false, true] where !(enabled && selected && running && undetermined) {
                        XCTAssertEqual(recovery.decision(enabled: enabled, hasSelection: selected, running: running,
                                                         undetermined: undetermined), .reconcile)
                    }
                }
            }
        }
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: true, running: true, undetermined: true), .request)
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: true, running: true, undetermined: true), .wait)
    }

    func testPauseOptOutAndRevocationCanReleaseBeforeAnAuthorizationRefreshFinishes() {
        var recovery = FocusAccessRecovery()
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: true, running: true, undetermined: true), .request)
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: true, running: false, undetermined: true), .reconcile)
        XCTAssertEqual(recovery.decision(enabled: false, hasSelection: true, running: true, undetermined: true), .reconcile)
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: false, running: true, undetermined: false), .reconcile)
        recovery.finish()
        XCTAssertEqual(recovery.decision(enabled: true, hasSelection: true, running: true, undetermined: true), .reconcile)
    }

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
        XCTAssertEqual(window.releaseWindowEnd.date?.timeIntervalSince(end), 16 * 60)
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

    func testExtensionMovesDeadlineAndPreservesRecordedWork() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var focus = ActiveFocus(task: task, minutes: 1, now: now)
        let firstDeadline = now.addingTimeInterval(60)
        focus.extendFiveMinutes(at: now.addingTimeInterval(30))
        XCTAssertEqual(FocusShieldWindow(focus, at: now)?.end.date, firstDeadline.addingTimeInterval(300))
        XCTAssertEqual(focus.entry(at: now.addingTimeInterval(30), note: "").seconds, 30)
        let afterReview = now.addingTimeInterval(3900)
        focus.extendFiveMinutes(at: afterReview)
        XCTAssertEqual(focus.entry(at: afterReview, note: "").seconds, 360)
        XCTAssertEqual(FocusShieldWindow(focus, at: afterReview)?.end.date, afterReview.addingTimeInterval(300))
        XCTAssertEqual(focus.targetSeconds, 660)
        XCTAssertEqual(task.minutes, 25)
    }

    func testExtensionRespectsPauseFinishAndMaximum() {
        let now = Date()
        var focus = ActiveFocus(task: task, minutes: 715, now: now)
        focus.clock = .paused(remaining: 50)
        focus.extendFiveMinutes(at: now)
        XCTAssertEqual(focus.clock, .paused(remaining: 350))
        XCTAssertNil(FocusShieldWindow(focus, at: now))
        XCTAssertFalse(focus.canExtend)
        let atLimit = focus
        focus.extendFiveMinutes(at: now)
        XCTAssertEqual(focus, atLimit)
        var stopped = ActiveFocus(task: task, now: now)
        stopped.clock = .finished(at: now, remaining: 50)
        let finished = stopped
        stopped.extendFiveMinutes(at: now)
        XCTAssertEqual(stopped, finished)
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
