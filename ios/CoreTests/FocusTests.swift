import XCTest
@testable import DeepCore

final class FocusTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testLaterMovesPreserveTaskDetailsAndStayOutOfDailyFocus() throws {
        var book = Journal()
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[],"later":[{"id":"idea","title":"Revise the opening","targetMinutes":35,
        "sortOrder":0,"createdAt":100000,"note":"Use the interview","link":"https://example.org","dueDay":"2027-02-02",
        "steps":[{"text":"Read the transcript","done":true}]}]}
        """
        XCTAssertEqual(try book.importDesktop(Data(backup.utf8)).tasks, 1)
        let original = try XCTUnwrap(book.openTasks(on: nil).first)
        let day = Journal.dayKey(start)
        XCTAssertNil(book.continuation(on: day))
        book.bringForward(taskID: original.id, to: day)
        book.begin(taskID: original.id, at: start)
        XCTAssertNil(book.active)
        XCTAssertNil(book.tasks[0].day)
        book.moveTask(original.id, to: .tomorrow, at: start)
        XCTAssertEqual(book.openTasks(on: TaskDestination.tomorrow.day(relativeTo: start)).first?.id, original.id)
        XCTAssertTrue(book.openTasks(on: day).isEmpty)
        book.moveTask(original.id, to: .today, at: start)
        book.begin(taskID: original.id, at: start)
        XCTAssertEqual(book.active?.targetSeconds, 2100)
        let running = book
        book.moveTask(original.id, to: .later, at: start)
        XCTAssertEqual(book, running)
        XCTAssertEqual(try book.importDesktop(Data(backup.utf8)).tasks, 0)
        book.finish(at: start.addingTimeInterval(15))
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "Read page four", markDone: false, at: start.addingTimeInterval(15))
        book.moveTask(original.id, to: .later, at: start)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(book.tasks, [original])
        XCTAssertEqual(book.pickup(for: original), "Read page four")
    }

    func testJotPreservesSelectionAndClockAndTomorrowUsesLocalCalendar() throws {
        var book = makeJournal()
        let focus = book.active
        let selection = book.selectedID
        for destination in TaskDestination.allCases {
            book.addTask(title: destination.rawValue, minutes: 10, steps: [], destination: destination,
                         selectForFocus: false, now: start)
            XCTAssertEqual(book.tasks.last?.day, destination.day(relativeTo: start))
        }
        XCTAssertEqual(book.active, focus)
        XCTAssertEqual(book.selectedID, selection)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let nearMidnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 30)))
        XCTAssertEqual(TaskDestination.tomorrow.day(relativeTo: nearMidnight, calendar: calendar), "2026-03-08")
    }

    func testHistorySearchCombinesLiteralTextAndNotesWithOneTotal() {
        var book = Journal()
        func entry(_ id: String, _ title: String, _ note: String?, _ seconds: Int) -> FocusEntry {
            FocusEntry(id: id, taskID: nil, title: title, startedAt: start, endedAt: start, seconds: seconds, note: note)
        }
        book.sessions = [entry("a", "Read the brief", "Look at 50%", 120), entry("b", "READ notes", "  \n ", 600),
                         entry("c", "Write", "Read page 8", 90)]
        let matches = book.matchingSessions(query: "  read ", notesOnly: true)
        XCTAssertEqual(matches.map(\.id), ["a", "c"])
        XCTAssertEqual(matches.reduce(0) { $0 + $1.seconds }, 210)
        XCTAssertEqual(book.matchingSessions(query: "%", notesOnly: false).map(\.id), ["a"])
        XCTAssertEqual(book.matchingSessions(query: " ", notesOnly: false), book.sessions)
        book.sessions[0].subject = "Neuroscience"
        XCTAssertEqual(book.matchingSessions(query: "neuro", notesOnly: true).map(\.id), ["a"])
    }

    func testEditingSavedNotePreservesSessionAndUpdatesPickupAndSearch() throws {
        var book = makeJournal()
        let task = book.tasks[0]
        let end = start.addingTimeInterval(120)
        let id = try XCTUnwrap(book.active?.id)
        book.finish(at: end)
        book.save(sessionID: id, note: "", markDone: false, at: end)
        book.begin(taskID: task.id, at: end)
        let original = book

        book.updateSessionNote(id: "missing", note: "Unrelated")
        XCTAssertEqual(book, original)
        book.updateSessionNote(id: id, note: "  Check the citation.\n")
        var expected = original
        expected.sessions[0].note = "Check the citation."
        XCTAssertEqual(book, expected)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(book.pickup(for: task), "Check the citation.")
        XCTAssertEqual(book.matchingSessions(query: "citation", notesOnly: true).map(\.id), [id])

        book.updateSessionNote(id: id, note: " \n")
        XCTAssertEqual(book, original)
        XCTAssertEqual(book.pickup(for: task), "Read the brief")
        XCTAssertTrue(book.matchingSessions(query: "", notesOnly: true).isEmpty)
    }

    func makeJournal(steps: [String] = ["Read the brief", "Draft the answer"]) -> Journal {
        var book = Journal()
        book.addTask(title: "Write the introduction", minutes: 25, steps: steps, now: start)
        book.begin(taskID: book.tasks[0].id, at: start)
        return book
    }

    func testHorizonFollowsFocusedTimeThroughPauseExtensionAndRelaunch() throws {
        var focus = try XCTUnwrap(makeJournal().active)
        XCTAssertEqual(focus.completedFraction(at: start.addingTimeInterval(-60)), 0)
        focus.pauseOrResume(at: start.addingTimeInterval(750))
        let resume = start.addingTimeInterval(2000)
        XCTAssertEqual(focus.completedFraction(at: resume), 0.5)
        focus.extendFiveMinutes(at: resume)
        focus = try JSONDecoder().decode(ActiveFocus.self, from: JSONEncoder().encode(focus))
        XCTAssertEqual(focus.completedFraction(at: resume), 750.0 / 1800, accuracy: 0.0001)
        focus.pauseOrResume(at: resume)
        XCTAssertEqual(focus.completedFraction(at: resume.addingTimeInterval(150)), 0.5)
        XCTAssertEqual(focus.completedFraction(at: resume.addingTimeInterval(1200)), 1)
    }

    func testSessionLengthAppliesToOneBlockAndSurvivesReload() throws {
        var book = Journal()
        book.addTask(title: "Read", minutes: 25, steps: [], now: start)
        let id = book.tasks[0].id
        for invalid in [0, 721] {
            book.begin(taskID: id, minutes: invalid, at: start)
            XCTAssertNil(book.active)
        }
        book.begin(taskID: id, minutes: 12, at: start)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        let end = start.addingTimeInterval(720)
        XCTAssertEqual(book.active?.endDate(at: end), end)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "", markDone: false, at: end)
        XCTAssertEqual(book.sessions.first?.seconds, 720)
        XCTAssertEqual(book.tasks[0].minutes, 25)
        book.begin(taskID: id, at: end)
        XCTAssertEqual(book.active?.targetSeconds, 1500)
    }

    func testPickupPrefersIdentityAndOnlyFallsBackToUnlinkedEntries() {
        var book = makeJournal()
        let task = book.tasks[0]
        func entry(_ id: String?, _ note: String) -> FocusEntry {
            FocusEntry(id: UUID().uuidString, taskID: id, title: task.title.uppercased(),
                       startedAt: start, endedAt: start, seconds: 0, note: note)
        }
        book.sessions = [entry("different-id", "Other draft")]
        XCTAssertEqual(book.pickup(for: task), "Read the brief")
        book.sessions.append(entry(nil, "Legacy draft"))
        XCTAssertEqual(book.pickup(for: task), "Legacy draft")
        book.addTask(title: task.title.lowercased(), minutes: 25, steps: ["Read the second brief"], now: start)
        XCTAssertEqual(book.pickup(for: task), "Read the brief")
        XCTAssertEqual(book.pickup(for: book.tasks[1]), "Read the second brief")
        var matching = entry(task.id, "This draft")
        matching.startedAt = start.addingTimeInterval(-60)
        book.sessions.append(matching)
        XCTAssertEqual(book.pickup(for: task), "This draft")
    }

    func testWeekUsesLocalStartDaysAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let march10 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 10)))
        func day(_ offset: Int) throws -> Date {
            try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: march10))
        }
        let dates = try [-7, -6, -2, -2, 0, 1].map { try day($0) }
        let entries = zip(dates, [999, 10, 30, 45, 20, 999]).map { date, seconds in
            FocusEntry(id: UUID().uuidString, taskID: nil, title: "Read", startedAt: date,
                       endedAt: date.addingTimeInterval(Double(seconds)), seconds: seconds, note: nil)
        }
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.startedAt) }
        let totals = DailyFocusTotal.lastSevenDays(ending: march10, calendar: calendar, entriesByDay: grouped)
        XCTAssertEqual(totals.map(\.seconds), [10, 0, 0, 0, 75, 0, 20])
        XCTAssertEqual(totals.last?.day, march10)
        XCTAssertEqual(DailyFocusTotal.lastSevenDays(ending: march10, calendar: calendar, entriesByDay: [:])
            .map(\.seconds), Array(repeating: 0, count: 7))
    }

    func testRestoresExpiredBlockAndSavesExactlyOnce() throws {
        var book = makeJournal()
        let id = try XCTUnwrap(book.active?.id)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        let later = start.addingTimeInterval(7200)
        XCTAssertEqual(book.active?.endDate(at: later), start.addingTimeInterval(1500))
        book.save(sessionID: id, note: "Recheck page 14", markDone: false, at: later)
        book.save(sessionID: id, note: "", markDone: true, at: later)
        XCTAssertEqual(book.sessions.count, 1)
        XCTAssertEqual(book.sessions[0].seconds, 1500)
        XCTAssertFalse(book.tasks[0].done)
        XCTAssertEqual(book.pickup(for: book.tasks[0]), "Recheck page 14")
    }

    func testPauseReopenResumeAndEarlyFinish() throws {
        var book = makeJournal(steps: [])
        book.pauseOrResume(at: start.addingTimeInterval(60))
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        let resumed = start.addingTimeInterval(5000)
        XCTAssertEqual(book.active?.remaining(at: resumed), 1440)
        book.pauseOrResume(at: resumed)
        book.finish(at: resumed.addingTimeInterval(20))
        let later = resumed.addingTimeInterval(150)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "", markDone: true, at: later)
        XCTAssertEqual(book.sessions.first?.seconds, 80)
        XCTAssertEqual(book.sessions.first?.endedAt, resumed.addingTimeInterval(20))
        XCTAssertTrue(book.tasks[0].done)
    }

    func testChecklistAndExplicitOverride() throws {
        var book = makeJournal(steps: ["Verify the quote"])
        let end = start.addingTimeInterval(1500)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "", markDone: true, at: end)
        XCTAssertTrue(book.tasks[0].done)
        XCTAssertFalse(book.tasks[0].steps[0].done)
    }

    func testShortHandoffThenNewerBlankSessionReturnsToChecklist() throws {
        var book = makeJournal()
        let first = book.tasks[0]
        book.addTask(title: "Check mail", minutes: 5, steps: [], now: start)
        let second = book.tasks[1]
        book.switchTask(to: second.id, note: "Look at page 14", at: start.addingTimeInterval(12))
        XCTAssertEqual(book.pickup(for: first), "Look at page 14")
        XCTAssertEqual(book.sessions[0].seconds, 12)
        book.switchTask(to: first.id, note: "", at: start.addingTimeInterval(14))
        XCTAssertEqual(book.sessions.count, 1)
        book.switchTask(to: second.id, note: "", at: start.addingTimeInterval(100))
        XCTAssertEqual(book.pickup(for: first), "Read the brief")
        book.switchTask(to: first.id, note: "", at: start.addingTimeInterval(10000))
        XCTAssertEqual(book.active?.taskID, second.id)
    }

    func testEarlierTasksComeForwardWithTheirOriginalIdentity() {
        var book = makeJournal()
        let original = book.tasks[0]
        let tomorrow = Journal.dayKey(start.addingTimeInterval(86400))
        XCTAssertTrue(book.openTasks(on: tomorrow).isEmpty)
        book.bringForward(taskID: original.id, to: tomorrow)
        XCTAssertEqual(book.selected(on: tomorrow)?.steps, original.steps)
        XCTAssertEqual(book.tasks.map(\.id), [original.id])
    }

    func testTypedTargetsMatchDesktopAndKeepLiteralTaskNames() throws {
        for (typed, expected) in [("20m", 20), ("45 min", 45), ("2 hours", 120), ("1h 30m", 90),
                                  ("1h15", 75), ("90 MINUTES", 90), ("25 hours", 720)] {
            let draft = TaskDraft("  Writing — First chapter " + typed + "  ")
            XCTAssertEqual(draft.title, "Writing — First chapter")
            XCTAssertEqual(draft.minutes, expected)
        }
        for title in ["Room 101", "30m", "Read 0m", "Read 3 chapters", "Museum", "250m swim", "1800m"] {
            let draft = TaskDraft(title)
            XCTAssertEqual(draft.title, title)
            XCTAssertNil(draft.minutes)
        }
        XCTAssertEqual(TaskDraft("“Run 10m”").title, "Run 10m")
        XCTAssertNil(TaskDraft("“Run 10m”").minutes)
        XCTAssertEqual(TaskDraft("\"Run 10m\" 25m").title, "Run 10m")
        XCTAssertEqual(TaskDraft("\"Run 10m\" 25m").minutes, 25)

        var journal = Journal()
        let typed = TaskDraft("History — Read field notes 1h15")
        journal.addTask(title: typed.title, minutes: try XCTUnwrap(typed.minutes), steps: [],
                        startImmediately: true, initialBlockMinutes: 10, now: Date())
        XCTAssertEqual(journal.tasks.first?.minutes, 75)
        XCTAssertEqual(journal.active?.title, "History — Read field notes")
        XCTAssertEqual(journal.active?.targetSeconds, 600)
    }

    func testQuickStartCreatesOneTaskAndOneRestorableSession() throws {
        var book = Journal()
        book.addTask(title: "   ", minutes: 25, steps: [], startImmediately: true, now: start)
        XCTAssertEqual(book, Journal())
        book.addTask(title: "  Revise the introduction  ", minutes: 25, steps: [], startImmediately: true, now: start)
        let running = book
        book.addTask(title: "Duplicate", minutes: 25, steps: [], startImmediately: true, now: start)
        XCTAssertEqual(book, running)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(book.tasks.count, 1)
        XCTAssertEqual(book.active?.taskID, book.tasks.first?.id)
        XCTAssertEqual(book.active?.title, "Revise the introduction")
        XCTAssertEqual(book.active?.targetSeconds, 1500)
    }

    func testContinueChoosesLastWorkedOpenTaskAndMovesItOnlyOnTap() throws {
        var book = makeJournal()
        let task = book.tasks[0]
        let tomorrow = start.addingTimeInterval(86400)
        let day = Journal.dayKey(tomorrow)
        let finish = start.addingTimeInterval(60)
        book.finish(at: finish)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "Compare the two sources", markDone: false, at: finish)
        book.addTask(title: task.title, minutes: 15, steps: [], now: finish)
        let untouched = book
        XCTAssertEqual(book.continuation(on: day)?.id, task.id)
        XCTAssertEqual(book.pickup(for: task), "Compare the two sources")
        book.continueTask(taskID: book.tasks[1].id, minutes: 10, at: tomorrow)
        book.continueTask(taskID: task.id, minutes: 0, at: tomorrow)
        XCTAssertEqual(book, untouched)
        book.continueTask(taskID: task.id, minutes: 10, at: tomorrow)
        let running = book
        book.continueTask(taskID: task.id, minutes: 10, at: tomorrow)
        XCTAssertEqual(book, running)
        XCTAssertEqual(book.active?.taskID, task.id)
        XCTAssertEqual(book.active?.targetSeconds, 600)
        XCTAssertEqual(book.tasks[0].day, day)
        XCTAssertEqual(book.tasks[0].steps, task.steps)
        XCTAssertEqual(book.tasks[1], untouched.tasks[1])
        XCTAssertEqual(book.sessions, untouched.sessions)
        XCTAssertNil(book.continuation(on: day))
    }

    func testUnfinishedWorkCanResumeAlongsidePlannedTaskAfterMissedDay() throws {
        var book = makeJournal()
        let writing = book.tasks[0]
        let end = start.addingTimeInterval(1500)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "Compare the abstracts", markDone: false, at: end)
        let nextVisit = start.addingTimeInterval(3 * 86400)
        let day = Journal.dayKey(nextVisit)
        book.addTask(title: "Prepare slides", minutes: 10, steps: [], now: nextVisit)
        let planned = book.tasks[1]
        XCTAssertEqual(book.selected(on: day)?.id, planned.id)
        XCTAssertEqual(book.continuation(on: day)?.id, writing.id)
        book.continueTask(taskID: writing.id, minutes: nil, at: nextVisit)
        XCTAssertEqual(book.active?.taskID, writing.id)
        XCTAssertEqual(book.tasks[1], planned)
        XCTAssertEqual(book.pickup(for: writing), "Compare the abstracts")
    }

    func testStartingLinkedPlannedWorkKeepsIdentityAndProtectsAnExistingSession() throws {
        var book = Journal()
        book.addTask(title: "Inspect the proof", minutes: 45, steps: ["Check assumptions"], destination: .later, now: start)
        let planned = try XCTUnwrap(book.tasks.first)
        book.addTask(title: "Outline the chapter", minutes: 10, steps: [], destination: .tomorrow, now: start)
        let other = book.tasks[1]
        book.startPlannedTask(planned.id, at: start)
        XCTAssertEqual(book.active?.taskID, planned.id)
        XCTAssertEqual(book.active?.targetSeconds, 2700)
        let moved = try XCTUnwrap(book.tasks.first { $0.id == planned.id })
        XCTAssertEqual(moved.steps, planned.steps)
        XCTAssertEqual(moved.day, Journal.dayKey(start))
        let running = book
        book.startPlannedTask(other.id, at: start.addingTimeInterval(2))
        XCTAssertEqual(book, running)
    }

    func testResumeFromAnOlderNoteKeepsTheExplicitStartingPointThroughRelaunch() throws {
        var book = Journal()
        book.addTask(title: "Review draft", minutes: 25, steps: [], destination: .later, now: start)
        let task = try XCTUnwrap(book.tasks.first)
        func entry(_ id: String, taskID: String, offset: Double) -> FocusEntry {
            let date = start.addingTimeInterval(offset)
            return FocusEntry(id: id, taskID: taskID, title: task.title, startedAt: date, endedAt: date,
                              seconds: 60, note: id)
        }
        book.sessions = [entry("Margins", taskID: task.id, offset: -7200),
                         entry("References", taskID: task.id, offset: -3600),
                         entry("Unrelated", taskID: "another-task", offset: -60)]
        XCTAssertEqual(book.pickup(for: task), "References")
        var other = book
        other.startPlannedTask(task.id, from: "Unrelated", at: start)
        XCTAssertNil(other.active?.pickupEntryID)
        XCTAssertEqual(other.pickup(for: task), "References")

        book.startPlannedTask(task.id, from: "Margins", at: start)
        book.pauseOrResume(at: start)
        book = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(book.pickup(for: task), "Margins")
        book.startPlannedTask(task.id, from: "References", at: start)
        XCTAssertEqual(book.pickup(for: task), "Margins")
        book.finish(at: start)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "Next paragraph", markDone: false, at: start)
        XCTAssertEqual(book.pickup(for: task), "Next paragraph")
    }

    func testScheduledWorkTakesPriorityAndCompletedOrFutureWorkIsNeverSuggested() {
        var book = Journal()
        let tomorrow = start.addingTimeInterval(86400)
        let day = Journal.dayKey(tomorrow)
        book.addTask(title: "Older", minutes: 25, steps: [], now: start.addingTimeInterval(-86400))
        book.addTask(title: "Yesterday", minutes: 25, steps: [], now: start)
        let earlierID = book.tasks[1].id
        book.addTask(title: "Future", minutes: 25, steps: [], now: tomorrow.addingTimeInterval(86400))
        XCTAssertEqual(book.continuation(on: day)?.id, earlierID)
        book.addTask(title: "Planned", minutes: 20, steps: [], now: tomorrow)
        XCTAssertNil(book.continuation(on: day))
        let scheduled = book
        book.continueTask(taskID: earlierID, minutes: nil, at: tomorrow)
        XCTAssertEqual(book, scheduled)
        for index in [0, 1, 3] { book.tasks[index].done = true }
        XCTAssertNil(book.continuation(on: day))
    }

    func testRoundTripAndInvalidFileRemainsRecoverable() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = JournalFile(url: dir.appendingPathComponent("journal.json"))
        XCTAssertEqual(try file.load(), Journal())
        let book = makeJournal()
        try file.store(book)
        XCTAssertEqual(try file.load(), book)
        try Data("broken".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.load())
        XCTAssertEqual(try String(contentsOf: file.url, encoding: .utf8), "broken")
    }

    func testOlderBackupsWithoutChecklistFields() throws {
        for version in [1, 2] {
            var book = Journal()
            let json = """
            {"version":\(version),"dailyItems":[{"id":"legacy","title":"Read","day":"2026-12-05"}],"sessions":[]}
            """
            _ = try book.importDesktop(Data(json.utf8))
            XCTAssertEqual(book.tasks.first?.steps, [])
            XCTAssertEqual(book.tasks.first?.minutes, 45)
        }
    }

    func testPickedCopiesSurvivePickerCleanupAndPreserveEditsAcrossOverlap() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let starter = directory.appendingPathComponent("starter.json")
        let archive = directory.appendingPathComponent("archive.json")
        let first = #"{"version":1,"dailyItems":[],"sessions":[{"id":"a","task":"Draft","startedAt":1000,"durationSeconds":600}]}"#
        let full = #"{"version":3,"dailyItems":[],"sessions":[{"id":"a","task":"Draft","startedAt":1000,"durationSeconds":600,"mood":8},{"id":"b","task":"Revise","startedAt":900000,"durationSeconds":120}]}"#
        try Data(first.utf8).write(to: starter)
        try Data(full.utf8).write(to: archive)
        var journal = makeJournal()
        let timer = journal.active
        let single = DesktopBackupInput.pickedCopy(starter)
        XCTAssertEqual(try journal.importDesktop(single.read()).sessions, 1)
        journal.updateSessionNote(id: "a", note: "Check the appendix.")

        let selection = [archive, starter].map(DesktopBackupInput.pickedCopy)
        try FileManager.default.removeItem(at: archive)
        try FileManager.default.removeItem(at: starter)
        var receipt = DesktopImportResult()
        for input in selection {
            receipt.include(try journal.importDesktop(input.read()))
        }
        XCTAssertEqual(receipt.message, "Added 1 focus session. Updated desktop details for 1 saved session.")
        let reloaded = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        XCTAssertEqual(reloaded.sessions.count, 2)
        XCTAssertEqual(reloaded.active, timer)
        let entry = try XCTUnwrap(reloaded.sessions.first { $0.id == "a" })
        XCTAssertEqual(entry.note, "Check the appendix.")
        XCTAssertEqual(entry.desktopContext?.mood, 8)
    }

    func testPickedCopiesSurfaceMissingAndOversizeFilesSeparately() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let missing = DesktopBackupInput.pickedCopy(url)
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try FileHandle(forWritingTo: url)
        try writer.truncate(atOffset: UInt64(DesktopBackupInput.byteLimit + 1))
        try writer.close()
        XCTAssertThrowsError(try missing.read()) { XCTAssertFalse($0 is BackupError) }
        XCTAssertThrowsError(try DesktopBackupInput.pickedCopy(url).read()) {
            XCTAssertEqual($0 as? BackupError, .tooLarge)
        }
    }

    func testDesktopImportPreservesIDsLocalEditsAndActiveBlock() throws {
        var book = makeJournal()
        let active = book.active
        let backup = """
        {"version":3,"dailyItems":[{"id":"t-1","title":"Essay","day":"2026-01-01","targetMinutes":35,"note":"Use the archive","dueDay":"2026-12-05","link":"https://example.org","steps":[{"text":"Edit","done":true}]}],
         "sessions":[{"id":"s-1","task":"Essay","itemId":"t-1","startedAt":1000000,"endedAt":1060000,"durationSeconds":60,"notes":"Last paragraph"},
                     {"id":"s-2","task":"Break","sessionType":"break","startedAt":1000000,"durationSeconds":60}]}
        """
        let result = try book.importDesktop(Data(backup.utf8))
        XCTAssertEqual(book.tasks[1].note, "Use the archive")
        XCTAssertEqual(book.tasks[1].dueDay, "2026-12-05")
        XCTAssertEqual(book.tasks[1].link, "https://example.org")
        XCTAssertEqual(result.tasks, 1)
        XCTAssertEqual(result.sessions, 1)
        book.tasks[1].title = "Local edit"
        XCTAssertEqual(try book.importDesktop(Data(backup.utf8)).tasks, 0)
        XCTAssertEqual(book.tasks[1].title, "Local edit")
        XCTAssertEqual(book.pickup(for: book.tasks[1]), "Last paragraph")
        XCTAssertEqual(book.sessions[0].startedAt.timeIntervalSince1970, 1000)
        XCTAssertEqual(book.active, active)
        let before = book
        XCTAssertThrowsError(try book.importDesktop(Data(backup.replacingOccurrences(of: "\"version\":3", with: "\"version\":9").utf8)))
        XCTAssertEqual(book, before)
    }
}

extension FocusTests {
    func testRemovalOnlyStopsTheReviewedSessionAndKeepsHistory() throws {
        var book = Journal()
        book.addTask(title: "Read", minutes: 5, steps: [], startImmediately: true, now: start)
        let task = try XCTUnwrap(book.tasks.first)
        let id = try XCTUnwrap(book.active?.id)
        let request = TaskRemoval(task, active: book.active)
        let finish = start.addingTimeInterval(300)
        book.save(sessionID: id, note: "Keep me", markDone: false, pickupAt: finish.addingTimeInterval(600), at: finish)
        XCTAssertFalse(book.removeTask(request))
        let saved = book
        book.begin(taskID: task.id, at: finish)
        XCTAssertFalse(book.removeTask(request))
        XCTAssertTrue(book.removeTask(TaskRemoval(task, active: book.active)))
        XCTAssertNil(book.active)
        XCTAssertNil(book.selectedID)
        XCTAssertNil(book.lastUnfinishedEntryID)
        XCTAssertTrue(book.tasks.isEmpty)
        XCTAssertEqual(book.sessions.first?.note, "Keep me")
        XCTAssertTrue(JournalRecovery.isConsistent(book))
        book = saved
        XCTAssertNotNil(book.sessions.first?.pickupAt)
        XCTAssertTrue(book.removeTask(TaskRemoval(task, active: nil)))
        XCTAssertNil(book.sessions.first?.pickupAt)
        XCTAssertFalse(book.removeTask(TaskRemoval(task, active: nil)))
    }

    func testRemovalDoesNotStopAnotherTasksTimerOrDeleteAnEdit() {
        var book = Journal()
        book.addTask(title: "A", minutes: 10, steps: [], startImmediately: true, now: start)
        book.addTask(title: "B", minutes: 5, steps: [], destination: .later, now: start)
        let clock = book.active
        let old = TaskRemoval(book.tasks[1], active: book.active)
        book.renamePlannedTask(old.id, title: "Edited")
        XCTAssertFalse(book.removeTask(old))
        XCTAssertTrue(book.removeTask(TaskRemoval(book.tasks[1], active: book.active)))
        XCTAssertEqual(book.active, clock)
        XCTAssertEqual(book.tasks.map(\.title), ["A"])
    }

    func testDirectionalPagingIgnoresEdgesAndVerticalScroll() {
        XCTAssertEqual(PageSwipe.step(x: -90, y: 10, startX: 210, width: 320, rtl: false), 1)
        XCTAssertEqual(PageSwipe.step(x: -90, y: 10, startX: 210, width: 320, rtl: true), -1)
        XCTAssertEqual(PageSwipe.step(x: 80, y: 20, startX: 70, width: 320, rtl: false), -1)
        XCTAssertEqual(PageSwipe.step(x: 90, y: 0, startX: 5, width: 320, rtl: false), 0)
        XCTAssertEqual(PageSwipe.step(x: 25, y: 3, startX: 180, width: 320, rtl: false), 0)
        XCTAssertEqual(PageSwipe.step(x: 80, y: 92, startX: 180, width: 320, rtl: false), 0)
    }
}
