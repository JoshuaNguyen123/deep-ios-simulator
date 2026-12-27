import Foundation
import XCTest
@testable import DeepCore

final class FocusCommandTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private var today: String { Journal.dayKey(now) }

    private func task(_ id: String, _ title: String, day: String?, minutes: Int = 40, done: Bool = false) -> FocusTask {
        FocusTask(id: id, title: title, day: day, minutes: minutes, steps: [], done: done)
    }

    private func assertIssue(_ issue: FocusCommandIssue, _ journal: Journal, _ command: FocusCommand, at date: Date? = nil,
                             file: StaticString = #filePath, line: UInt = #line) {
        var copy = journal
        XCTAssertThrowsError(try copy.perform(command, at: date ?? now), file: file, line: line) {
            XCTAssertEqual($0 as? FocusCommandIssue, issue, file: file, line: line)
        }
        XCTAssertEqual(copy, journal, "A refused command must not change the journal.", file: file, line: line)
    }

    func testStartUsesTodaysNextTaskThenEarlierWorkThenFreeFocus() throws {
        var journal = Journal()
        journal.tasks = [task("a", "Read", day: today), task("b", "Write", day: today, minutes: 90)]
        journal.selectedID = "b"
        XCTAssertEqual(try journal.perform(.start(title: nil, minutes: nil), at: now), "Focusing for 1 hour 30 minutes.")
        XCTAssertEqual(journal.active?.taskID, "b")

        let earlier = Journal.dayKey(now.addingTimeInterval(-86_400))
        journal = Journal()
        journal.tasks = [task("old", "Draft", day: earlier)]
        XCTAssertEqual(try journal.perform(.start(title: "  ", minutes: 15), at: now), "Focusing for 15 minutes.")
        XCTAssertEqual(journal.active?.taskID, "old")
        XCTAssertEqual(journal.tasks.first?.day, today)
        XCTAssertEqual(journal.tasks.first?.minutes, 40, "A shorter block keeps the task's own target.")

        journal = Journal()
        XCTAssertEqual(try journal.perform(.start(title: nil, minutes: nil), at: now), "Focusing for 25 minutes.")
        XCTAssertEqual(journal.active?.title, "Free focus")
        XCTAssertEqual(journal.tasks.count, 1)
    }

    func testStartByNameReusesAnOpenTask() throws {
        var journal = Journal()
        journal.tasks = [task("done", "Read chapter four", day: today, done: true),
                         task("later", "Read chapter four", day: nil),
                         task("bio", "Biology — Label the diagram", day: today)]
        var byName = journal
        _ = try byName.perform(.start(title: "read Chapter Four", minutes: nil), at: now)
        XCTAssertEqual(byName.active?.taskID, "later")
        XCTAssertEqual(byName.tasks.first { $0.id == "later" }?.day, today)
        XCTAssertEqual(byName.tasks.count, 3)

        var withoutSubject = journal
        _ = try withoutSubject.perform(.start(title: "label the diagram", minutes: nil), at: now)
        XCTAssertEqual(withoutSubject.active?.taskID, "bio")
    }

    func testStartByNewNameUnderstandsTheTypedShorthand() throws {
        var journal = Journal()
        XCTAssertEqual(try journal.perform(.start(title: "Essay outline #History 45m", minutes: nil), at: now),
                       "Focusing for 45 minutes.")
        XCTAssertEqual(journal.active?.title, "History — Essay outline")
        XCTAssertEqual(journal.tasks.first?.day, today)

        journal = Journal()
        _ = try journal.perform(.start(title: "Essay outline 45m", minutes: 10), at: now)
        XCTAssertEqual(journal.active?.targetSeconds, 600, "An explicit length wins over the typed one.")
    }

    func testStartNeverReplacesASessionAndRejectsImpossibleLengths() throws {
        for minutes in [0, -5, 721] { assertIssue(.invalidMinutes, Journal(), .start(title: "Read", minutes: minutes)) }
        var journal = Journal()
        _ = try journal.perform(.start(title: "Read", minutes: 25), at: now)
        let running = journal
        XCTAssertEqual(try journal.perform(.start(title: "Write", minutes: 5), at: now.addingTimeInterval(60)),
                       "You already have a session open.")
        XCTAssertEqual(journal, running)
        assertIssue(.needsReview, journal, .start(title: nil, minutes: nil), at: now.addingTimeInterval(1500))
    }

    func testPauseAndResumeAreSafeToRepeat() throws {
        for command in [FocusCommand.pause, .resume, .extend, .finish] { assertIssue(.noSession, Journal(), command) }
        var journal = Journal()
        _ = try journal.perform(.start(title: "Read", minutes: 25), at: now)
        let later = now.addingTimeInterval(300)
        XCTAssertEqual(try journal.perform(.resume, at: later), "Focusing, 20 minutes left.")
        XCTAssertEqual(try journal.perform(.pause, at: later), "Paused with 20 minutes left.")
        let paused = journal
        XCTAssertEqual(try journal.perform(.pause, at: later.addingTimeInterval(600)), "Paused with 20 minutes left.")
        XCTAssertEqual(journal, paused)
        let back = later.addingTimeInterval(900)
        XCTAssertEqual(try journal.perform(.resume, at: back), "Focusing, 20 minutes left.")
        XCTAssertEqual(journal.active?.clock, .running(until: back.addingTimeInterval(1200)))
        assertIssue(.needsReview, journal, .pause, at: back.addingTimeInterval(1201))
        assertIssue(.needsReview, journal, .resume, at: back.addingTimeInterval(1201))
    }

    func testExtendAndFinish() throws {
        var journal = Journal()
        _ = try journal.perform(.start(title: "Read", minutes: 25), at: now)
        XCTAssertEqual(try journal.perform(.extend, at: now.addingTimeInterval(1470)), "Added 5 minutes. 6 minutes left.")
        XCTAssertEqual(journal.active?.targetSeconds, 1800)
        // After the bell, the extra time counts from the request.
        XCTAssertEqual(try journal.perform(.extend, at: now.addingTimeInterval(2400)), "Added 5 minutes. 5 minutes left.")
        XCTAssertEqual(try journal.perform(.finish, at: now.addingTimeInterval(2460)), "Your session is ready to save.")
        let finished = journal
        XCTAssertEqual(try journal.perform(.finish, at: now.addingTimeInterval(2500)), "Your session is ready to save.")
        XCTAssertEqual(journal, finished)
        assertIssue(.needsReview, journal, .extend, at: now.addingTimeInterval(2500))

        journal = Journal()
        _ = try journal.perform(.start(title: "Read", minutes: 720), at: now)
        assertIssue(.atLimit, journal, .extend)
    }

    func testAnOldLiveActivityButtonCannotChangeTheNextSession() throws {
        var journal = Journal()
        journal.tasks = [task("a", "Read", day: today), task("b", "Write", day: today)]
        _ = try journal.perform(.start(title: "Read", minutes: nil), at: now)
        let first = try XCTUnwrap(journal.active?.id)
        journal.switchTask(to: "b", note: "", at: now.addingTimeInterval(120))
        let second = try XCTUnwrap(journal.active?.id)
        XCTAssertNotEqual(first, second)
        let switched = journal
        for command in [FocusCommand.pause, .resume, .extend] {
            XCTAssertThrowsError(try journal.perform(command, session: first, at: now.addingTimeInterval(125))) {
                XCTAssertEqual($0 as? FocusCommandIssue, .replaced)
            }
        }
        XCTAssertEqual(journal, switched)
        _ = try journal.perform(.pause, session: second, at: now.addingTimeInterval(125))
        XCTAssertNotEqual(journal, switched)
    }

    func testRepliesDoNotSpeakTaskNames() throws {
        var journal = Journal()
        var replies = [try journal.perform(.start(title: "Private plan", minutes: 25), at: now)]
        for command in [FocusCommand.pause, .resume, .extend, .finish] { replies.append(try journal.perform(command, at: now)) }
        XCTAssertFalse(replies.contains { $0.contains("Private plan") })
    }
}
