import Foundation
import XCTest
@testable import DeepCore

final class DailyFocusTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func entry(_ day: Int, _ hour: Int = 9, seconds: Int = 1800, title: String = "Study — Read",
                       interruptions: Int? = nil) -> FocusEntry {
        let start = date(day, hour)
        var result = FocusEntry(id: "\(day)-\(hour)", title: title, startedAt: start,
                                endedAt: start.addingTimeInterval(Double(seconds)), seconds: seconds, note: nil)
        if let interruptions { result.desktopContext = DesktopSessionContext(interruptions: interruptions) }
        return result
    }

    func testTagAndDurationInEitherOrderAndLiteralTitles() {
        for input in ["Practice scales #Guitar 15m", "Practice scales 15 minutes #Guitar"] {
            let draft = TaskDraft(input)
            XCTAssertEqual(draft.title, "Guitar — Practice scales")
            XCTAssertEqual(draft.minutes, 15)
            XCTAssertEqual(FocusEntry.subject(in: draft.title), "Guitar")
        }
        XCTAssertEqual(TaskDraft("講義 #日本語").title, "日本語 — 講義")
        XCTAssertEqual(TaskDraft("“Run 10m” #Training").title, "Training — Run 10m")
        XCTAssertEqual(TaskDraft("“Review #work” 5m").title, "Review #work")
        for title in ["Work — Review #later", "Ticket #123", "Read C#", "#Study", "Look #",
                      "Read #" + String(repeating: "x", count: 49)] {
            XCTAssertEqual(TaskDraft(title).title, title)
        }
    }

    func testOptionalSubjectUsesTheSameInsightsKeyAsTypedShorthand() {
        let draft = TaskDraft("Practice scales 15m")
        XCTAssertEqual(draft.title(in: " Guitar "), TaskDraft("Practice scales #Guitar 15m").title)
        XCTAssertEqual(draft.title(in: "Music theory"), "Music theory — Practice scales")
        XCTAssertEqual(draft.title(in: "  "), "Practice scales")
        XCTAssertEqual(draft.minutes, 15)
        XCTAssertEqual(TaskDraft("Practice scales #Guitar").title(in: "Work"), "Guitar — Practice scales")
        XCTAssertNil(TaskDraft(" ").title(in: "Study"))
        XCTAssertNil(draft.title(in: "Work — Reading"))
        XCTAssertNil(draft.title(in: String(repeating: "x", count: 49)))
    }

    func testTurningTheDialTracksTheFingerAndClampsAtBothEnds() {
        let radius = 180.0
        let center = CGPoint(x: 184, y: 24)
        func point(minutes: Double) -> CGPoint {
            let angle = minutes * TaskDial.radiansPerMinute
            return CGPoint(x: 184 + sin(angle) * radius, y: 24 + radius * (1 - cos(angle)))
        }
        for delta in [-12.0, -1, 0, 0.25, 1, 10, 17] {
            let moved = TaskDial.offset(from: center, to: point(minutes: delta), center: CGPoint(x: 184, y: radius + 24))
            XCTAssertEqual(moved, -delta, accuracy: 0.0001)
            let reverse = TaskDial.offset(from: point(minutes: delta), to: center, center: CGPoint(x: 184, y: radius + 24))
            XCTAssertEqual(moved + reverse, 0, accuracy: 0.0001)
        }
        XCTAssertEqual(TaskDial.position(-0.5), 1)
        XCTAssertEqual(TaskDial.position(900), 720)
        XCTAssertEqual(TaskDial.position(12.6).rounded(), 13)
    }

    func testTurningAfterATypedShortcutKeepsTheSubjectAndLiteralTitle() {
        for input in ["Practice scales #Guitar 15m", "Practice scales 15m #Guitar", "“Run 10m” #Training 20m"] {
            let draft = TaskDraft(input)
            let editable = TaskDraft(draft.editableTitle)
            XCTAssertEqual(editable.title(in: draft.typedSubject ?? ""), draft.title)
            XCTAssertNil(editable.minutes)
        }
    }

    func testWelcomeUsesLocalDaysThroughSpringForwardAndNeverFutureOrUnsavedTime() {
        let now = date(9, 0)
        let future = entry(9, 10)
        let empty = entry(8, 11, seconds: 0)
        func reading(_ entries: [FocusEntry]) -> DailyFocus.Reading? {
            DailyFocus(entries: entries + [future, empty], now: now, calendar: calendar).reading
        }
        XCTAssertNil(reading([]))
        XCTAssertEqual(reading([entry(8, 0), entry(8, 22), entry(7, 23)]), .yesterday(seconds: 3600, subject: "Study"))
        XCTAssertEqual(reading([entry(8), entry(8, 20, title: "Work — Draft")]), .yesterday(seconds: 3600, subject: nil))
        XCTAssertEqual(reading([entry(2), entry(3), entry(6)]), .week(seconds: 3600, days: 2))
        XCTAssertEqual(reading([entry(1)]), .last(seconds: 1800, subject: "Study"))
    }

    func testCoachUsesOnlyQualifyingPhoneComparisonsFromInsights() {
        let now = date(12)
        var sessions: [FocusEntry] = []
        for day in 1...5 {
            var quiet = entry(day, 8)
            quiet.runs = [FocusRun(start: quiet.startedAt, end: quiet.endedAt)]
            var busy = entry(day, 15)
            busy.endedAt.addTimeInterval(60)
            busy.runs = [FocusRun(start: busy.startedAt, end: busy.startedAt.addingTimeInterval(900)),
                         FocusRun(start: busy.startedAt.addingTimeInterval(960), end: busy.endedAt)]
            sessions += [quiet, busy]
        }
        func read(_ entries: [FocusEntry]) -> DailyFocus {
            DailyFocus(entries: entries, now: now, calendar: calendar)
        }
        let insight = FocusInsights(entries: sessions, tasks: [], period: .month, now: now, calendar: calendar)
        XCTAssertEqual(insight.phoneQuality?.bestPart?.0, .morning)
        XCTAssertEqual(read(sessions).reading, .pauses(.morning))
        XCTAssertEqual(read(sessions).rhythm.suggestedHour, insight.rhythm.suggestedHour)
        XCTAssertNotEqual(read(Array(sessions.dropLast())).reading, .pauses(.morning))
        let desktop = (1...6).flatMap { [entry($0, 8, interruptions: 0), entry($0, 15, interruptions: 2)] }
        XCTAssertNotEqual(read(desktop).reading, .pauses(.morning))
    }

    func testPetalsAndLevelsUseSavedTimeWithStableSubjectIdentity() throws {
        var imported = entry(5, seconds: 3600, title: "Untitled")
        imported.subject = " study "
        let entries = [imported, entry(4, seconds: 4 * 3600), entry(2, seconds: 300, title: "Free focus"),
                       entry(7, seconds: 0), entry(8), entry(4, 14, seconds: 900, title: "Guitar — Warm up")]
        let growth = FocusGrowth(entries: entries, now: date(7), calendar: calendar)
        XCTAssertEqual(growth.activeDays, 3)
        XCTAssertEqual(growth.seconds, 5 * 3600 + 1200)
        XCTAssertEqual(growth.petals.map(\.subjectID), [nil, "study", "guitar", "study"])
        XCTAssertEqual(growth.petals[1].colorIndex, growth.petals[3].colorIndex)
        XCTAssertEqual(growth.subjects.count, 2)
        let study = try XCTUnwrap(growth.subjects.first)
        XCTAssertEqual(study.level, 2)
        XCTAssertEqual(study.progress, 0)
        XCTAssertEqual(study.secondsToNext, 18000)
        XCTAssertEqual(study.blocks, 2)
        let guitar = try XCTUnwrap(growth.subjects.last)
        XCTAssertEqual(guitar.level, 1)
        XCTAssertEqual(guitar.progress, 0.05, accuracy: 1e-8)
    }

    func testBadgeThresholdsExcludeShortOrUnmeasuredStretchesAndCombineOnlyOneSubject() {
        var entries = (1...4).map { entry($0, seconds: 7200, interruptions: 0) }
        entries += [entry(5, seconds: 3600), entry(5, 13, seconds: 299, title: "Free focus", interruptions: 0),
                    entry(6, seconds: 3600, title: "Work — Review", interruptions: 1)]
        let before = FocusGrowth(entries: entries, now: date(8), calendar: calendar)
        XCTAssertEqual(before.badges.map(\.value), [6, 4, 9 * 3600])
        XCTAssertEqual(before.badges.map(\.earned), [false, false, false])
        var native = entry(7, seconds: 3600)
        native.runs = [FocusRun(start: native.startedAt, end: native.endedAt)]
        let after = FocusGrowth(entries: entries + [native], now: date(8), calendar: calendar)
        XCTAssertEqual(after.badges.map(\.earned), [true, true, true])
    }

    func testMorningHandoffKeepsSubjectNoteEstimateAndTimeAfterRelaunch() throws {
        let local = Calendar.current
        let now = local.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!
        let next = local.date(byAdding: .day, value: 1, to: now)!
        var journal = Journal()
        journal.addTask(title: "Another task", minutes: 45, steps: [], destination: .tomorrow, now: now)
        let draft = TaskDraft("Practice scales #Guitar 15m")
        journal.addTask(title: draft.title, minutes: try XCTUnwrap(draft.minutes), steps: [], startImmediately: true, now: now)
        let active = try XCTUnwrap(journal.active)
        let end = now.addingTimeInterval(420)
        journal.finish(at: end)
        journal.save(sessionID: active.id, note: "Start in C minor", markDone: false, firstTomorrow: true, at: end)
        var restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        let first = try XCTUnwrap(restored.selected(on: Journal.dayKey(next)))
        XCTAssertEqual(first.id, active.taskID)
        XCTAssertEqual(restored.pickup(for: first), "Start in C minor")
        let daily = DailyFocus(entries: restored.sessions, now: next, calendar: local)
        XCTAssertEqual(daily.reading, .yesterday(seconds: 420, subject: "Guitar"))
        XCTAssertEqual(daily.focusedToday, 0)
        let growth = FocusGrowth(entries: restored.sessions, now: next, calendar: local)
        XCTAssertEqual(growth.subjects.first?.seconds, 420)
        XCTAssertEqual(growth.badges[1].value, 1)
        restored.begin(taskID: first.id, at: next)
        XCTAssertEqual(restored.active?.targetSeconds, 900)
        XCTAssertEqual(restored.sessions.count, 1)
    }
}
