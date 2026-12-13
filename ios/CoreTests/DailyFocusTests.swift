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

    func testFlowerBreakdownUsesVisiblePageAndIncludesUntaggedSessions() {
        let report = FocusGrowth(entries: [entry(1), entry(2), entry(3, title: "Free focus"),
                                            entry(4, title: "Music — Practice")],
                                 now: date(5), calendar: calendar)
        let page = report.breakdown(for: report.petals.dropFirst())
        XCTAssertEqual(page.map(\.name), ["Study", "Music", "No subject"])
        XCTAssertEqual(page.map(\.count), [1, 1, 1])
        XCTAssertEqual(report.breakdown(for: report.petals.prefix(2)).first?.count, 2)
        XCTAssertTrue(report.breakdown(for: report.petals.prefix(0)).isEmpty)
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

    func testTodaySeparatesOnlyTheRecognizedSubjectFromTheHeading() {
        let title = TaskDraft("Revise the introduction #Study 45m").title
        XCTAssertEqual(FocusEntry.taskHeading(for: title).subject, "Study")
        XCTAssertEqual(FocusEntry.taskHeading(for: title).task, "Revise the introduction")
        XCTAssertEqual(FocusEntry.taskHeading(for: "Music theory – Chapter 3 — Chords").task, "Chapter 3 — Chords")
        XCTAssertEqual(FocusEntry.taskHeading(for: "研究 — 資料").task, "資料")
        for label in ["Thirty-minute read", "Choose a task", "Finish — ", String(repeating: "x", count: 49) + " — task"] {
            XCTAssertNil(FocusEntry.taskHeading(for: label).subject)
            XCTAssertEqual(FocusEntry.taskHeading(for: label).task, label)
        }
    }

    func testUnstartedAndOlderSubjectsRemainAvailableWithoutCreditingEstimates() throws {
        let now = date(12)
        var journal = Journal()
        journal.addTask(title: "Music theory — Write notes", minutes: 30, steps: [], destination: .later, now: now)
        journal.addTask(title: "Music   Theory — First chapter", minutes: 60, steps: [], destination: .tomorrow, now: now)
        let entries = (1...7).map { entry($0, seconds: 600, title: "Course \($0) — Read") }
        let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        let groups = SavedSubject.choices(tasks: restored.tasks, entries: entries, now: now)
        XCTAssertEqual(groups.count, 8)
        XCTAssertEqual(groups.last?.id, "music theory")
        XCTAssertEqual(groups.last?.seconds, 0)
        XCTAssertEqual(groups.first(where: { $0.id == "course 1" })?.seconds, 600)
        let report = FocusInsights(entries: entries, tasks: restored.tasks, period: .all, now: now, calendar: calendar)
        XCTAssertEqual(report.subjects.count, 7)
        XCTAssertEqual(report.seconds, 4200)
    }

    func testTwoTasksInOneSubjectUseRecordedTimeInEachPeriod() throws {
        let start = date(15)
        var journal = Journal()
        journal.sessions = [entry(1, seconds: 900, title: "Music theory — Sight reading")]
        let list = SavedSubject.choices(tasks: journal.tasks, entries: journal.sessions, now: start)
        let name = try XCTUnwrap(list.first?.name)
        for (offset, title) in ["Chords", "Scales"].enumerated() {
            let begin = start.addingTimeInterval(Double(offset * 3600))
            let end = begin.addingTimeInterval(Double((offset + 1) * 300))
            let group = offset == 0 ? name : "  Music   THEORY "
            journal.addTask(title: try XCTUnwrap(TaskDraft(title).title(in: group)), minutes: 45,
                            steps: [], startImmediately: true, now: begin)
            let session = try XCTUnwrap(journal.active)
            journal.finish(at: end)
            journal.save(sessionID: session.id, note: "", markDone: true, at: end)
        }
        let now = date(16)
        let choices = SavedSubject.choices(tasks: journal.tasks, entries: journal.sessions, now: now)
        XCTAssertEqual(choices.count, 1)
        XCTAssertEqual(choices.first?.seconds, 1800)
        let week = FocusInsights(entries: journal.sessions, tasks: journal.tasks, period: .week, now: now, calendar: calendar)
        XCTAssertEqual(week.subjects.map(\.seconds), [900])
        XCTAssertEqual(week.tasks.count, 2)
        XCTAssertEqual(week.subjects.first?.entries.count, 2)
        let all = FocusInsights(entries: journal.sessions, period: .all, now: now, calendar: calendar)
        XCTAssertEqual(all.subjects.map(\.seconds), [1800])
        let growth = FocusGrowth(entries: journal.sessions, now: now, calendar: calendar)
        XCTAssertEqual(growth.subjects.map(\.seconds), [1800])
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

extension DailyFocusTests {
    func testCharacterStatsUseSavedTimeAndDistinctLocalDays() {
        let now = date(14)
        let first = [entry(1, seconds: 1800), entry(1, 13, seconds: 1800, title: "study — Review"),
                     entry(4, seconds: 1799, title: "Work — Read"),
                     entry(6, seconds: 0), entry(15, seconds: 3600)]
        let a = FocusGrowth(entries: first, now: now, calendar: calendar)
        XCTAssertEqual(a.traits.map(\.count), [2, 2, 1])
        XCTAssertEqual(a.traits.map(\.level), [1, 1, 2])
        XCTAssertEqual(a.traits.map(\.remaining), [3, 3, 1])
        XCTAssertEqual(a.traits[2].progress, 1799.0 / 3600, accuracy: 0.00001)
        let more = first + [entry(7, title: "A walk"), entry(9), entry(13, seconds: 1801, title: "Work — Revise")]
        let b = FocusGrowth(entries: more.reversed(), now: now, calendar: calendar)
        XCTAssertEqual(b.traits.map(\.level), [2, 2, 3])
        XCTAssertEqual(b.traits.map(\.count), [5, 5, 2])
        XCTAssertEqual(b.traits.map(\.progress), [0, 0, 0])
        let empty = FocusGrowth(entries: [], now: now, calendar: calendar)
        XCTAssertEqual(empty.traits.map(\.level), [1, 1, 1])
    }
}

extension DailyFocusTests {
    func testPersonalTintsAreLegibleEvenForExtremeChoices() {
        for rgb in [0, 0xffffff, 0x0000ff, 0xff0000, 0x00ff00, 0xcd89e0, 0xf1ff00, 0x303033] {
            let pigment = FocusPigment(rgb)
            for increased in [true, false] {
                let required = increased ? 7.0 : 4.5
                let ink = pigment.tone(light: false, increased: increased)
                let fill = pigment.tone(light: true, increased: increased)
                XCTAssertGreaterThanOrEqual((FocusPigment(0xf2f2f7).luminance + 0.05) / (ink.luminance + 0.05), required)
                XCTAssertGreaterThanOrEqual((fill.luminance + 0.05) / (FocusPigment(0x1c1c1e).luminance + 0.05), required)
            }
        }
    }
}

extension DailyFocusTests {
    func testReflectionIsSearchableButNotAPickupOrNotification() throws {
        let now = Date()
        let finish = now.addingTimeInterval(600)
        var journal = Journal()
        journal.addTask(title: "Read chapter two", minutes: 10, steps: [], startImmediately: true, now: now)
        let id = try XCTUnwrap(journal.active?.id)
        journal.finish(at: finish)
        journal.save(sessionID: id, note: "Start on page 30", markDone: false,
                     pickupAt: finish.addingTimeInterval(1800), mood: 8, reflection: "  I felt rested. \n", at: finish)
        var saved = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        let entry = try XCTUnwrap(saved.matchingSessions(query: "RESTED", notesOnly: true).first)
        XCTAssertEqual(entry.reflection, "I felt rested.")
        XCTAssertEqual(entry.localMood, 8)
        XCTAssertEqual(entry.note, "Start on page 30")
        XCTAssertNotNil(entry.pickupAt)
        XCTAssertEqual(saved.pickup(for: try XCTUnwrap(saved.tasks.first)), "Start on page 30")
        saved.updateSessionNote(id: id, note: "")
        XCTAssertEqual(saved.matchingSessions(query: "", notesOnly: true).count, 1)
        XCTAssertNotEqual(saved.pickup(for: try XCTUnwrap(saved.tasks.first)), "I felt rested.")
        saved.updateReflection(id: id, text: " \n ")
        XCTAssertNil(saved.sessions.first?.reflection)
        XCTAssertTrue(saved.matchingSessions(query: "", notesOnly: true).isEmpty)
    }

    func testFinishedTaskCanHaveAReflectionWithoutAPickup() throws {
        let now = Date()
        var journal = Journal()
        journal.addTask(title: "Practice", minutes: 5, steps: [], startImmediately: true, now: now)
        let id = try XCTUnwrap(journal.active?.id)
        let end = now.addingTimeInterval(300)
        journal.save(sessionID: id, note: "", markDone: true, mood: 10, reflection: "Good tempo", at: end)
        XCTAssertTrue(journal.tasks.first?.done == true)
        XCTAssertEqual(journal.sessions.first?.reflection, "Good tempo")
        XCTAssertNil(journal.sessions.first?.note)
        XCTAssertEqual(journal.sessions.first?.moodRating, 10)
    }
}
