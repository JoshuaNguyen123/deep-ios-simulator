import Foundation
import XCTest
@testable import DeepCore

final class PickupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func save(_ title: String, note: String, in journal: inout Journal, at date: Date) throws -> FocusEntry {
        journal.addTask(title: title, minutes: 25, steps: [], startImmediately: true, now: date)
        let id = try XCTUnwrap(journal.active?.id)
        journal.finish(at: date)
        journal.save(sessionID: id, note: note, markDone: false, pickupAt: date.addingTimeInterval(3600), at: date)
        return try XCTUnwrap(journal.sessions.last)
    }

    func testSavePersistsReminderAndWidgetRestartsThatSessionOnly() throws {
        var journal = Journal()
        let first = try save("Write", note: "First source", in: &journal, at: now)
        let latest = try save("Write", note: "Second source", in: &journal, at: now.addingTimeInterval(10))
        journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        XCTAssertEqual(journal.pickupWidgetState, .ready(entryID: latest.id, title: "", note: nil))
        journal.continueFromWidget(entryID: first.id, at: now)
        XCTAssertNil(journal.active)
        journal.updateSessionNote(id: latest.id, note: "Updated source")
        XCTAssertEqual(journal.pickupWidgetState, .ready(entryID: latest.id, title: "", note: nil))
        journal.continueFromWidget(entryID: latest.id, at: now)
        XCTAssertEqual(journal.active?.pickupEntryID, latest.id)
        XCTAssertEqual(journal.active?.taskID, latest.taskID)
        XCTAssertNil(journal.sessions.last?.pickupAt)
        XCTAssertEqual(journal.sessions.last?.note, "Updated source")
        XCTAssertEqual(journal.sessions.first?.pickupAt, first.pickupAt)
        let active = journal.active
        journal.continueFromWidget(entryID: first.id, at: now)
        XCTAssertEqual(journal.active, active)
        journal.pauseOrResume(at: now)
        XCTAssertEqual(journal.pickupWidgetState, .paused(title: "", seconds: 1500, targetSeconds: 1500))
        journal.finish(at: now)
        XCTAssertEqual(journal.pickupWidgetState, .review(title: ""))
        journal.save(sessionID: try XCTUnwrap(active?.id), note: "", markDone: true, pickupAt: now.addingTimeInterval(3600), at: now)
        XCTAssertNil(journal.sessions.last?.pickupAt)
        XCTAssertEqual(journal.pickupWidgetState, .ready(entryID: first.id, title: "", note: nil))
        journal.completePlannedTask(try XCTUnwrap(first.taskID))
        XCTAssertNil(journal.sessions.first?.pickupAt)
        XCTAssertEqual(journal.pickupWidgetState, .empty)
    }

    func testPublicWidgetDataOmitsJournalTextUnlessTitlesAreRequested() throws {
        var journal = Journal()
        let entry = try save("Private task", note: "Private note", in: &journal, at: now)
        journal.updateReflection(id: entry.id, text: "Personal reflection")
        XCTAssertEqual(journal.pickupWidgetState, .ready(entryID: entry.id, title: "", note: nil))
        XCTAssertEqual(journal.pickupWidgetState(showTitles: true), .ready(entryID: entry.id, title: "Private task", note: nil))
        journal.continueFromWidget(entryID: entry.id, at: now)
        XCTAssertEqual(journal.active?.title, "Private task")
        let deadline = now.addingTimeInterval(1500)
        XCTAssertEqual(journal.pickupWidgetState, .running(title: "", until: deadline, targetSeconds: 1500))
        XCTAssertEqual(journal.pickupWidgetState(showTitles: true), .running(title: "Private task", until: deadline, targetSeconds: 1500))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(journal.pickupWidgetState), as: UTF8.self).contains("Private"))
        journal.finish(at: now)
        XCTAssertEqual(journal.pickupWidgetState, .review(title: ""))
    }

    func testWidgetLinksRejectExtraAuthorityAndRoutingInformation() throws {
        for raw in ["deepfocus://continue?entry=one&entry=two", "deepfocus://continue/path?entry=one",
                    "deepfocus://guest@continue?entry=one", "deepfocus://continue:443?entry=one",
                    "deepfocus://continue?entry=one#ignored"] {
            XCTAssertNil(PickupWidgetState.entryID(in: try XCTUnwrap(URL(string: raw))))
        }
    }

    func testCancelOrSkipReminderKeepsExactNoteAndOneSavedEntry() throws {
        var journal = Journal()
        let entry = try save("Outline", note: "Compare arguments", in: &journal, at: now)
        journal.cancelPickupReminder(entryID: entry.id)
        XCTAssertNil(journal.sessions.first?.pickupAt)
        XCTAssertEqual(journal.sessions.first?.note, entry.note)
        journal.save(sessionID: entry.id, note: "Duplicate", markDone: false, pickupAt: now, at: now)
        XCTAssertEqual(journal.sessions.count, 1)
        journal.startPlannedTask(try XCTUnwrap(entry.taskID), at: now)
        journal.finish(at: now)
        journal.save(sessionID: try XCTUnwrap(journal.active?.id), note: "", markDone: false, pickupAt: now.addingTimeInterval(-1), at: now)
        XCTAssertNil(journal.sessions.last?.pickupAt)
    }

    func testOldJournalsPickLatestOpenHistoryAndWidgetURLsRoundTrip() throws {
        let json = #"{"version":1,"tasks":[{"id":"t","title":"Draft","minutes":5,"steps":[],"done":false}],"sessions":[{"id":"a&b/? #","taskID":"t","title":"Draft","startedAt":0,"endedAt":10,"seconds":10,"note":"Try again"}]}"#
        let journal = try JSONDecoder().decode(Journal.self, from: Data(json.utf8))
        XCTAssertNil(journal.sessions[0].pickupAt)
        let state = journal.pickupWidgetState
        XCTAssertEqual(state, .ready(entryID: "a&b/? #", title: "", note: nil))
        XCTAssertEqual(PickupWidgetState.entryID(in: state.url), journal.sessions[0].id)
        XCTAssertNil(PickupWidgetState.entryID(in: PickupWidgetState.empty.url))
        XCTAssertNil(PickupWidgetState.entryID(in: try XCTUnwrap(URL(string: "deepfocus://continue?entry="))))
        XCTAssertNil(PickupWidgetState.entryID(in: try XCTUnwrap(URL(string: "https://continue?entry=other"))))
    }

    func testWidgetWithBlankNoteDoesNotReintroduceAnOlderInstruction() throws {
        var journal = Journal()
        let previous = try save("Write", note: "Already fixed", in: &journal, at: now)
        let taskID = try XCTUnwrap(previous.taskID)
        journal.startPlannedTask(taskID, at: now)
        journal.finish(at: now)
        let id = try XCTUnwrap(journal.active?.id)
        journal.save(sessionID: id, note: "", markDone: false, at: now)
        XCTAssertEqual(journal.pickupWidgetState, .ready(entryID: id, title: "", note: nil))
        journal.continueFromWidget(entryID: id, at: now)
        XCTAssertEqual(journal.pickup(for: try XCTUnwrap(journal.tasks.first)), "Write")
    }

    func testScheduleFirstPickupPreservesNoteAndSelectionAcrossMidnight() throws {
        var journal = Journal()
        journal.addTask(title: "Read", minutes: 10, steps: [], destination: .tomorrow, now: now)
        journal.addTask(title: "Write", minutes: 25, steps: [], startImmediately: true, now: now)
        let focus = try XCTUnwrap(journal.active)
        journal.addTask(title: "Edit", minutes: 10, steps: [], now: now)
        let selected = journal.selectedID
        journal.finish(at: now)
        journal.save(sessionID: focus.id, note: "Open the second draft", markDone: false, mood: 8, firstTomorrow: true, at: now)
        journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        let tomorrow = try XCTUnwrap(TaskDestination.tomorrow.day(relativeTo: now))
        XCTAssertNil(journal.active)
        XCTAssertEqual(journal.selectedID, selected)
        XCTAssertEqual(journal.selected(on: Journal.dayKey(now))?.title, "Edit")
        XCTAssertEqual(journal.openTasks(on: tomorrow).map(\.title), ["Write", "Read"])
        let next = try XCTUnwrap(journal.selected(on: tomorrow))
        XCTAssertEqual(journal.pickup(for: next), "Open the second draft")
        XCTAssertEqual(journal.sessions.first?.localMood, 8)
        XCTAssertNil(journal.sessions.first?.pickupAt)
        journal.prioritize(try XCTUnwrap(journal.tasks.last(where: { $0.title == "Read" })?.id), at: now)
        XCTAssertEqual(journal.selected(on: tomorrow)?.title, "Read")
        XCTAssertEqual(journal.selectedID, selected)
    }

    func testFinishedTaskAndStaleReviewCannotChangeTomorrow() throws {
        var journal = Journal()
        journal.addTask(title: "Plan", minutes: 10, steps: [], startImmediately: true, now: now)
        let id = try XCTUnwrap(journal.active?.id)
        journal.finish(at: now)
        journal.save(sessionID: id, note: "", markDone: true, firstTomorrow: true, at: now)
        journal.save(sessionID: id, note: "", markDone: false, firstTomorrow: true, at: now)
        XCTAssertTrue(journal.openTasks(on: TaskDestination.tomorrow.day(relativeTo: now)).isEmpty)
        XCTAssertEqual(journal.sessions.count, 1)
        XCTAssertTrue(journal.tasks[0].done)
    }

    func testTimerTimelineFollowsPauseExtensionAndExpiryWithoutAppRefresh() throws {
        var journal = Journal()
        journal.addTask(title: "Write", minutes: 25, steps: [], startImmediately: true, now: now)
        let deadline = now.addingTimeInterval(1500)
        let initial = journal.pickupWidgetState
        XCTAssertEqual(initial, .running(title: "", until: deadline, targetSeconds: 1500))
        XCTAssertEqual(initial.timeline(at: now).map { $0.0 }, [now, deadline])
        XCTAssertEqual(initial.timeline(at: deadline).map { $0.1 }, [.review(title: "")])
        journal.pauseOrResume(at: now.addingTimeInterval(90.2))
        let paused = journal.pickupWidgetState
        XCTAssertEqual(paused, .paused(title: "", seconds: 1410, targetSeconds: 1500))
        XCTAssertEqual(paused.timeline(at: deadline).map { $0.1 }, [paused])
        journal.active?.extendFiveMinutes(at: deadline)
        XCTAssertEqual(journal.pickupWidgetState, .paused(title: "", seconds: 1710, targetSeconds: 1800))
        journal.pauseOrResume(at: deadline)
        let resumed = journal.pickupWidgetState.timeline(at: deadline)
        XCTAssertEqual(resumed.count, 2)
        XCTAssertEqual(try XCTUnwrap(resumed.last?.0).timeIntervalSince(deadline), 1709.8, accuracy: 0.01)
        XCTAssertEqual(resumed.last?.1, .review(title: ""))
        XCTAssertEqual(journal.pickupWidgetState.url.absoluteString, "deepfocus://focus")
    }

    func testOlderTimerSnapshotsDecodeWithoutInventingRemainingTime() throws {
        let data = Data(#"{"paused":{"title":"Read"}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PickupWidgetState.self, from: data), .paused(title: "Read"))
        let running = Data(#"{"running":{"title":"Read","until":10}}"#.utf8)
        let old = try JSONDecoder().decode(PickupWidgetState.self, from: running)
        XCTAssertEqual(old, .running(title: "Read", until: Date(timeIntervalSinceReferenceDate: 10)))
    }
}

extension PickupTests {
    func testWidgetClockSurvivesUnavailableDetailsAndRejectsStaleGeneration() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WidgetSnapshotStore(directory: folder)
        let clock = folder.appendingPathComponent("pickup-widget.json")
        let details = folder.appendingPathComponent("pickup-details.json")
        let first = PickupWidgetState.running(title: "Secret essay", until: now, targetSeconds: 1500)
        XCTAssertTrue(try store.writeIfChanged(first))
        XCTAssertFalse(try store.writeIfChanged(first))
        XCTAssertEqual(store.read()?.state, first)
        let generic = PickupWidgetState.running(title: "", until: now, targetSeconds: 1500)
        XCTAssertEqual(store.read(includeDetails: false)?.state, generic)
        XCTAssertFalse(try String(contentsOf: clock, encoding: .utf8).contains("Secret essay"))
        let old = try Data(contentsOf: details)
        try FileManager.default.removeItem(at: details)
        XCTAssertEqual(store.read()?.state, generic)
        XCTAssertEqual(store.read()?.awaitingUnlock, true)
        let second = PickupWidgetState.running(title: "Another task", until: now, targetSeconds: 1500)
        XCTAssertTrue(try store.writeIfChanged(second))
        try old.write(to: details)
        XCTAssertEqual(store.read()?.state, generic)
        XCTAssertTrue(try store.writeIfChanged(second))
        XCTAssertEqual(store.read()?.state, second)
        XCTAssertTrue(try store.writeIfChanged(generic))
        XCTAssertFalse(FileManager.default.fileExists(atPath: details.path))
        XCTAssertEqual(store.read()?.awaitingUnlock, false)
        XCTAssertEqual(store.read()?.state, generic)
    }

    func testWidgetMigrationDropsLegacyTextAndKeepsPickupIDPrivate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WidgetSnapshotStore(directory: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clock = folder.appendingPathComponent("pickup-widget.json")
        let details = folder.appendingPathComponent("pickup-details.json")
        let ready = PickupWidgetState.ready(entryID: "private-id", title: "private-title", note: "private-note")
        try JSONEncoder().encode(["state": ready]).write(to: clock)
        XCTAssertNil(store.read())
        XCTAssertTrue(try store.writeIfChanged(ready))
        XCTAssertFalse(try String(contentsOf: clock, encoding: .utf8).contains("private-"))
        XCTAssertFalse(try String(contentsOf: details, encoding: .utf8).contains("private-note"))
        XCTAssertEqual(store.read()?.state, .ready(entryID: "private-id", title: "private-title", note: nil))
        XCTAssertEqual(store.read(includeDetails: false)?.state, .empty)
        XCTAssertTrue(try store.writeIfChanged(.empty))
        XCTAssertFalse(FileManager.default.fileExists(atPath: details.path))
        XCTAssertEqual(store.read()?.state, .empty)
    }
}

extension PickupTests {
    func testCompletionAlertsTrackTheRunningSessionAndItsExactDeadline() throws {
        var journal = Journal()
        journal.addTask(title: "Read", minutes: 5, steps: [], startImmediately: true, now: now)
        let first = try XCTUnwrap(CompletionAlertPlan(journal.active, enabled: true, now: now))
        XCTAssertEqual(first.deadline, now.addingTimeInterval(300))
        XCTAssertTrue(first.matches(session: first.sessionID, scheduled: first.deadline))
        XCTAssertFalse(first.matches(session: "earlier", scheduled: first.deadline))
        XCTAssertFalse(first.matches(session: first.sessionID, scheduled: nil))
        XCTAssertNil(CompletionAlertPlan(journal.active, enabled: false, now: now))
        XCTAssertNil(CompletionAlertPlan(journal.active, enabled: true, now: first.deadline))
        XCTAssertNil(CompletionAlertPlan(nil, enabled: true, now: now))
        journal.pauseOrResume(at: now.addingTimeInterval(25))
        XCTAssertNil(CompletionAlertPlan(journal.active, enabled: true, now: now.addingTimeInterval(26)))
        journal.pauseOrResume(at: now.addingTimeInterval(90))
        let resumed = try XCTUnwrap(CompletionAlertPlan(journal.active, enabled: true, now: now.addingTimeInterval(90)))
        XCTAssertEqual(resumed.deadline, first.deadline.addingTimeInterval(65))
        XCTAssertFalse(resumed.matches(session: first.sessionID, scheduled: first.deadline))
        journal.active?.extendFiveMinutes(at: now.addingTimeInterval(110))
        let extended = try XCTUnwrap(CompletionAlertPlan(journal.active, enabled: true, now: now.addingTimeInterval(110)))
        XCTAssertFalse(extended.matches(session: resumed.sessionID, scheduled: resumed.deadline))
        journal.finish(at: now.addingTimeInterval(120))
        XCTAssertNil(CompletionAlertPlan(journal.active, enabled: true, now: now.addingTimeInterval(120)))
    }
}

extension PickupTests {
    func testNotificationsReserveTimerSlotsAndRefillAfterDeadlines() {
        var entries = (0..<80).map { index in
            FocusEntry(id: "id-\(index)", title: "Private", startedAt: now, endedAt: now,
                       seconds: 0, pickupAt: now.addingTimeInterval(Double(index) * 60))
        }
        entries.reverse()
        let first = PickupSchedule(entries, now: now)
        XCTAssertEqual(first.upcoming.count, 62)
        XCTAssertEqual(first.upcoming.first?.id, "id-1")
        XCTAssertEqual(first.upcoming.last?.id, "id-62")
        XCTAssertEqual(first.deferred, 17)
        entries[0].pickupAt = nil
        let later = PickupSchedule(entries, now: now.addingTimeInterval(1200))
        XCTAssertEqual(later.upcoming.first?.id, "id-21")
        XCTAssertEqual(later.upcoming.last?.id, "id-78")
        XCTAssertEqual(later.deferred, 0)
    }
}
