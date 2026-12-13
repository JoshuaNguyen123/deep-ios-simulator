import XCTest
@testable import DeepCore

final class ReminderSyncTests: XCTestCase {
    private let list = "writing"
    private let tomorrow = "2026-12-07"
    private var journal: Journal {
        var book = Journal()
        book.reminders = ReminderSettings(listID: list)
        return book
    }

    private func record(_ id: String, title: String = "Read", day: String? = nil,
                        done: Bool = false, external: String = "", origin: String? = nil) -> ReminderRecord {
        ReminderRecord(id: id, externalID: external, originTaskID: origin,
                       fields: ReminderFields(title: title, day: day, done: done))
    }

    func testImportDeduplicatesByIdentityAndSkipsPreviouslyCompleted() throws {
        var book = journal
        let remote = [record("a"), record("b"), record("old", done: true)]
        XCTAssertTrue(book.reconcileReminders(remote, listID: list).isEmpty)
        let ids = book.tasks.map(\.id)
        XCTAssertEqual(Set(ids).count, 2)
        let data = try JSONEncoder().encode(book)
        var reopened = try JSONDecoder().decode(Journal.self, from: data)
        XCTAssertTrue(reopened.reconcileReminders(remote.reversed(), listID: list).isEmpty)
        XCTAssertEqual(ids, reopened.tasks.map(\.id))
    }

    func testCombinesDifferentFieldEditsAndPreservesFocusDetails() throws {
        var book = journal
        _ = book.reconcileReminders([record("a")], listID: list)
        book.tasks[0].day = tomorrow
        book.tasks[0].minutes = 45
        book.tasks[0].steps = [TaskStep(text: "Annotate", done: true)]
        book.tasks[0].note = "Start on page 12"
        book.tasks[0].dueDay = "2026-12-12"
        let writes = book.reconcileReminders([record("a", title: "Read edits", done: true)], listID: list)
        let write = try XCTUnwrap(writes.first)
        XCTAssertEqual(write.itemID, "a")
        XCTAssertEqual(write.fields, ReminderFields(title: "Read edits", day: tomorrow, done: true))
        XCTAssertEqual(book.tasks[0].minutes, 45)
        XCTAssertEqual(book.tasks[0].steps.first?.done, true)
        XCTAssertEqual(book.tasks[0].note, "Start on page 12")
        XCTAssertEqual(book.tasks[0].dueDay, "2026-12-12")
        XCTAssertTrue(book.reconcileReminders([record("a", title: "Read edits", day: tomorrow)], listID: list).isEmpty)
        XCTAssertFalse(book.tasks[0].done)
    }

    func testDuplicateOrMissingExternalIDsNeverJoinDifferentTasks() {
        var book = journal
        _ = book.reconcileReminders([record("old")], listID: list)
        _ = book.reconcileReminders([record("new", title: "Different")], listID: list)
        XCTAssertEqual(book.tasks.map(\.title), ["Read", "Different"])
        _ = book.reconcileReminders([record("x", external: "shared"), record("y", external: "shared")], listID: list)
        XCTAssertEqual(book.tasks.count, 4)
    }

    func testReconnectAfterMovedItemAndRecoverUnacknowledgedWrite() {
        var book = journal
        _ = book.reconcileReminders([record("a", external: "stable")], listID: list)
        let imported = book.tasks[0].id
        book.reminders?.listID = nil
        XCTAssertTrue(book.reconcileReminders([], listID: list).isEmpty)
        book.reminders?.listID = list
        XCTAssertTrue(book.reconcileReminders([], listID: list).isEmpty)
        XCTAssertTrue(book.reconcileReminders([record("b", title: "New title", external: "stable")], listID: list).isEmpty)
        XCTAssertEqual(book.tasks[0].id, imported)
        book.tasks.append(FocusTask(id: "mine", title: "Outline", day: nil, minutes: 10, steps: [], done: false))
        let pending = book.reconcileReminders([], listID: list)
        XCTAssertEqual(pending.map(\.taskID), ["mine"])
        XCTAssertNil(pending.first?.itemID)
        let returned = record("from-write", title: "Outline", origin: "mine")
        XCTAssertTrue(book.reconcileReminders([returned], listID: list).isEmpty)
        XCTAssertEqual(book.tasks.count, 2)
        XCTAssertEqual(book.reminders?.links[list]?["mine"]?.itemID, "from-write")
    }

    func testPlanCanRenameAndCompleteWithoutAffectingHistory() throws {
        var book = journal
        _ = book.reconcileReminders([record("a")], listID: list)
        let id = book.tasks[0].id
        book.renamePlannedTask(id, title: "  ")
        XCTAssertEqual(book.tasks[0].title, "Read")
        book.renamePlannedTask(id, title: " Read edits ")
        book.completePlannedTask(id)
        let write = try XCTUnwrap(book.reconcileReminders([record("a")], listID: list).first)
        XCTAssertEqual(write.fields, ReminderFields(title: "Read edits", day: nil, done: true))
        XCTAssertTrue(book.sessions.isEmpty)
    }

    func testConflictAndActiveTaskSettleAfterSession() {
        var book = journal
        let today = Journal.dayKey(.now)
        _ = book.reconcileReminders([record("a", day: today)], listID: list)
        book.begin(taskID: book.tasks[0].id, at: .now)
        let edit = record("a", title: "Remote", day: tomorrow)
        XCTAssertTrue(book.reconcileReminders([edit], listID: list).isEmpty)
        XCTAssertEqual(book.tasks.count, 1)
        XCTAssertEqual(book.tasks[0].title, "Read")
        book.active = nil
        book.tasks[0].title = "Local"
        _ = book.reconcileReminders([edit], listID: list)
        XCTAssertEqual(book.tasks[0].title, "Remote")
        XCTAssertEqual(book.tasks[0].day, tomorrow)
    }

    func testReminderLinkOpensTheSameTaskAfterImportOnAnotherDevice() throws {
        let id = "writing/2? &3"
        let link = try XCTUnwrap(ReminderTaskURL.make(id))
        XCTAssertEqual(ReminderTaskURL.taskID(link), id)
        XCTAssertNil(ReminderTaskURL.taskID(try XCTUnwrap(URL(string: "https://task?id=other"))))
        var book = journal
        _ = book.reconcileReminders([record("r", origin: id)], listID: list)
        XCTAssertEqual(book.tasks.first?.id, id)
    }

    func testOlderJournalStartsWithConnectionsOff() throws {
        let book = try JSONDecoder().decode(Journal.self, from: Data(#"{"version":1,"tasks":[],"sessions":[]}"#.utf8))
        XCTAssertNil(book.calendarEnabled)
        XCTAssertNil(book.reminders)
    }
}

extension ReminderSyncTests {
    func testAmbiguousEventKitSnapshotCannotChangeOrDuplicateTasks() {
        var book = journal
        _ = book.reconcileReminders([record("a")], listID: list)
        let original = book
        for invalid in [[record("a", title: "Changed"), record("a")], [record("")]] {
            XCTAssertTrue(book.reconcileReminders(invalid, listID: list).isEmpty)
            XCTAssertEqual(book, original)
        }
        _ = book.reconcileReminders([record("a", title: "Recovered")], listID: list)
        XCTAssertEqual(book.tasks.map(\.title), ["Recovered"])
    }
}

extension ReminderSyncTests {
    func testLocalDeleteSurvivesSyncWithoutWritingToAppleReminders() throws {
        var book = journal
        let remote = record("incoming", title: "Sensitive plan", external: "icloud1")
        _ = book.reconcileReminders([remote], listID: list)
        XCTAssertTrue(book.removeTask(TaskRemoval(book.tasks[0], active: nil)))
        let encoded = try JSONEncoder().encode(book)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("Sensitive plan"))
        book = try JSONDecoder().decode(Journal.self, from: encoded)
        XCTAssertTrue(book.reconcileReminders([remote], listID: list).isEmpty)
        XCTAssertTrue(book.tasks.isEmpty)
        let migrated = record("newID", title: "Sensitive plan", external: "icloud1")
        XCTAssertTrue(book.reconcileReminders([migrated, record("unrelated")], listID: list).isEmpty)
        XCTAssertEqual(book.tasks.map(\.title), ["Read"])
    }
}
