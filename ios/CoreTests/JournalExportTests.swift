import Foundation
import XCTest
@testable import DeepCore

final class JournalExportTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_710_020_000.5)

    private func example() -> Journal {
        let task = FocusTask(id: "1", title: "Study — Read", day: nil, minutes: 25,
                             steps: [TaskStep(text: "Footnotes", done: false)], done: false)
        let entry = FocusEntry(id: "2", taskID: task.id, title: "Study — Read, \"then\" write",
                               startedAt: now.addingTimeInterval(-75), endedAt: now, seconds: 75,
                               note: "\t=SUM(1,2)", targetSeconds: 1500, desktopContext: .init(mood: 3, interruptions: 2),
                               localMood: 8, reflection: "Mañana\n雪")
        var old = entry
        old.id = "3"
        old.startedAt = .distantPast
        old.endedAt = old.startedAt.addingTimeInterval(75)
        old.localMood = nil
        old.reflection = nil
        old.note = "@danger"
        return Journal(tasks: [task], sessions: [entry, old], selectedID: task.id,
                       reminders: .init(listID: "device-only-id"), calendarEnabled: true)
    }

    func testExportKeepsTheWholeJournalExcludingDeviceConnections() throws {
        struct Archive: Decodable {
            let exportedAt: Date
            let journal: Journal
        }
        let snapshot = example()
        let data = try JournalExportFormat.journal.data(from: snapshot, at: now)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let result = try decoder.decode(Archive.self, from: data)
        XCTAssertEqual(result.exportedAt, now)
        var expected = snapshot
        expected.reminders = nil
        expected.calendarEnabled = nil
        XCTAssertEqual(result.journal, expected)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("device-only-id"))
        XCTAssertEqual(snapshot.reminders?.listID, "device-only-id")
    }

    func testSessionCSVUsesAllDatesAndQuotesSpreadsheetText() throws {
        let data = try JournalExportFormat.sessions.data(from: example(), at: now)
        let csv = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(csv.hasPrefix("\u{feff}Started UTC,Ended UTC,Task,Subject,Seconds"))
        XCTAssertTrue(csv.contains("\"Read, \"\"then\"\" write\",\"Study\",\"75\",\"1500\",\"8\",\"Mañana\n雪\",\"'\t=SUM(1,2)\""))
        XCTAssertTrue(csv.contains("\"3\",\"\",\"'@danger\""))
        XCTAssertEqual(csv.components(separatedBy: "\r\n").count, 4)
        XCTAssertFalse(csv.contains("device-only-id"))
        XCTAssertFalse(csv.contains("Footnotes"))
    }

    func testTasksCanBeExportedBeforeTheFirstSession() throws {
        var snapshot = example()
        snapshot.sessions = []
        let data = try JournalExportFormat.journal.data(from: snapshot, at: now)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("Footnotes"))
        let csv = try JournalExportFormat.sessions.data(from: snapshot, at: now)
        XCTAssertEqual(String(decoding: csv, as: UTF8.self).components(separatedBy: "\r\n").count, 2)
    }
}

final class JournalDraftFileTests: XCTestCase {
    func testReviewChoicesStayWithSessionAndTomorrowDoesNotDriftAfterRelaunch() throws {
        let drafts = [ReviewChoices.moodKey("A"): "8", ReviewChoices.planKey("A"): "2026-12-13",
                      ReviewChoices.moodKey("B"): "11"]
        let resumed = ReviewChoices(sessionID: "A", drafts: drafts, today: "2026-12-13")
        XCTAssertEqual(resumed.mood, 8)
        XCTAssertTrue(resumed.firstTomorrow)
        let nextDay = ReviewChoices(sessionID: "A", drafts: drafts, today: "2026-12-14")
        XCTAssertFalse(nextDay.firstTomorrow)
        XCTAssertEqual(nextDay.mood, 8)
        let other = ReviewChoices(sessionID: "B", drafts: drafts, today: "2026-12-13")
        XCTAssertNil(other.mood)
        XCTAssertFalse(other.firstTomorrow)
    }

    func testHistoryRecoveryDistinguishesClearedValuesAndKeepsOtherDrafts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = JournalDraftFile(url: directory.appendingPathComponent("recovery.json"))
        let entry = FocusEntry(id: "entry", title: "Reading", startedAt: .distantPast,
                               endedAt: .distantPast, seconds: 0, note: "Saved", localMood: 6)
        var edit = HistoryEditDraft(entry: entry, drafts: [:])
        XCTAssertTrue(edit.changes.isEmpty)
        edit.note = ""
        edit.mood = nil
        edit.reflection = "Keep going"
        try file.update(edit.changes)
        let values = try file.contents()
        XCTAssertEqual(values[HistoryEditDraft.entryKey], entry.id)
        let recovered = HistoryEditDraft(entry: entry, drafts: values)
        XCTAssertNil(recovered.mood)
        XCTAssertEqual(recovered.note, "")
        XCTAssertEqual(recovered.reflection, "Keep going")
        edit.note = "Saved"
        edit.mood = 9
        try file.update(edit.changes, removing: HistoryEditDraft.keys(for: entry.id, current: nil))
        let revised = try file.contents()
        XCTAssertNil(revised["deep.historyNoteDraft.text.entry"])
        XCTAssertEqual(HistoryEditDraft(entry: entry, drafts: revised).mood, 9)
        try file.update([HistoryEditDraft.entryKey: "other", "deep.historyNoteDraft.text.other": "Other"])
        try file.update([:], removing: HistoryEditDraft.keys(for: entry.id, current: "other"))
        XCTAssertEqual(try file.contents(), [HistoryEditDraft.entryKey: "other", "deep.historyNoteDraft.text.other": "Other"])
    }

    func testInterruptedEditsRecoverSeparatelyAndClearOnErase() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("recovery.json")
        let file = JournalDraftFile(url: target)
        XCTAssertEqual(try file.contents(), [:])
        try file.update(["note": "First step", "reflection": "What I learned"])
        try file.update(["note": "Second step"])
        XCTAssertEqual(try JournalDraftFile(url: target).contents(), ["note": "Second step", "reflection": "What I learned"])
        try file.update([:], removing: ["reflection"])
        XCTAssertEqual(try file.contents(), ["note": "Second step"])
        try file.clear()
        try file.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testBoundedImportReadsExactLimitAndRejectsExtraByte() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data().write(to: url)
        let file = try FileHandle(forUpdating: url)
        defer { try? file.close() }
        XCTAssertTrue(try DesktopBackupInput.readLimited(file).isEmpty)
        try file.truncate(atOffset: UInt64(DesktopBackupInput.byteLimit))
        try file.seek(toOffset: 0)
        XCTAssertEqual(try DesktopBackupInput.readLimited(file).count, DesktopBackupInput.byteLimit)
        try file.write(contentsOf: Data([1]))
        try file.seek(toOffset: 0)
        XCTAssertThrowsError(try DesktopBackupInput.readLimited(file)) { error in
            guard case BackupError.tooLarge = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testImportedIdentifiersAreKeysAndCannotBecomeFilePaths() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("data/recovery.json")
        let draft = JournalDraftFile(url: target)
        try draft.update(["../sample": "Text", "other": "Keep"])
        XCTAssertEqual(try draft.contents()["../sample"], "Text")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("sample").path))
        try draft.update([:], removing: ["../sample", "other"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }
}

extension JournalExportTests {
    func testRecoverJSONPreservesPrivateJournalAndPausesTimerAtExport() throws {
        var source = example()
        source.sessions[0].pickupAt = now.addingTimeInterval(800)
        source.tasks[0].day = Journal.dayKey(now)
        source.begin(taskID: "1", at: now.addingTimeInterval(-73))
        let data = try JournalExportFormat.journal.data(from: source, at: now)
        var target = Journal()
        let proposal = try JournalRecovery(data, current: target)
        XCTAssertEqual(target, Journal())
        XCTAssertTrue(proposal.replaces)
        XCTAssertEqual(proposal.sessionCount, 2)
        try proposal.apply(to: &target)
        XCTAssertEqual(target.tasks, source.tasks)
        XCTAssertEqual(target.sessions[0].reflection, "Mañana\n雪")
        XCTAssertNil(target.sessions[0].pickupAt)
        XCTAssertNil(target.reminders)
        XCTAssertNil(target.calendarEnabled)
        XCTAssertEqual(target.active?.clock, .paused(remaining: 1427))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = JournalFile(url: url)
        try file.store(target)
        XCTAssertEqual(try file.load(), target)
    }

    func testEmergencyRecoveryOnlyReplacesTheReviewedDamagedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = JournalFile(url: dir.appendingPathComponent("journal.json"))
        let source = example()
        let backup = try JournalExportFormat.journal.data(from: source, at: now)
        let review = try JournalRecovery(backup, current: Journal())
        let damaged = Data("{".utf8)
        XCTAssertThrowsError(try file.replaceDamaged(damaged, with: review))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        try damaged.write(to: file.url)
        XCTAssertThrowsError(try file.load()) { error in
            guard case JournalFile.ReadIssue.damaged(let copy) = error else { return XCTFail("Missing recovery copy") }
            XCTAssertEqual(copy, damaged)
        }
        var single = source
        single.sessions.removeLast()
        let csv = try JournalExportFormat.sessions.data(from: single, at: now)
        let additions = try JournalRecovery(csv, current: Journal())
        XCTAssertThrowsError(try file.replaceDamaged(damaged, with: additions))
        XCTAssertEqual(try Data(contentsOf: file.url), damaged)
        let changed = Data("changed".utf8)
        try changed.write(to: file.url)
        XCTAssertThrowsError(try file.replaceDamaged(damaged, with: review))
        XCTAssertEqual(try Data(contentsOf: file.url), changed)
        let newer = Data(#"{"version":42,"newField":true}"#.utf8)
        try newer.write(to: file.url)
        XCTAssertThrowsError(try file.replaceDamaged(newer, with: review)) { error in
            guard case JournalFile.ReadIssue.newerVersion = error else { return XCTFail("Expected unsupported version") }
        }
        XCTAssertEqual(try Data(contentsOf: file.url), newer)
        try file.store(single)
        XCTAssertThrowsError(try file.replaceDamaged(Data(contentsOf: file.url), with: review))
        XCTAssertEqual(try file.load(), single)
        try damaged.write(to: file.url)
        try file.replaceDamaged(damaged, with: review)
        XCTAssertEqual(try file.load(), review.result)
    }

    func testRestoreRejectsDuplicatesCorruptionAndChangesAfterPreview() throws {
        var source = example()
        let valid = try JournalExportFormat.journal.data(from: source, at: now)
        var current = Journal()
        let prepared = try JournalRecovery(valid, current: current)
        current.tasks = source.tasks
        XCTAssertThrowsError(try prepared.apply(to: &current))
        XCTAssertTrue(current.sessions.isEmpty)
        source.tasks.append(source.tasks[0])
        var data = try JournalExportFormat.journal.data(from: source, at: now)
        XCTAssertThrowsError(try JournalRecovery(data, current: current))
        data = try JournalExportFormat.journal.data(from: Journal(), at: now)
        XCTAssertThrowsError(try JournalRecovery(data, current: current))
        XCTAssertThrowsError(try JournalRecovery(Data("{}".utf8), current: current))
        current.active = ActiveFocus(task: current.tasks[0], now: now)
        XCTAssertThrowsError(try JournalRecovery(valid, current: current))
    }

    func testSessionRecoveryHandlesQuotedNewlinesAndSkipsAlreadySavedRows() throws {
        var source = example()
        source.sessions[1].startedAt = now.addingTimeInterval(-3_003)
        source.sessions[1].endedAt = now.addingTimeInterval(-2_928)
        source.sessions[0].importedPauseCount = 4
        let file = try JournalExportFormat.sessions.data(from: source, at: now)
        var target = Journal(tasks: source.tasks)
        let plan = try JournalRecovery(file, current: target)
        XCTAssertFalse(plan.replaces)
        XCTAssertEqual(plan.sessionCount, 2)
        try plan.apply(to: &target)
        XCTAssertEqual(target.tasks, source.tasks)
        XCTAssertEqual(target.sessions[0].reflection, "Mañana\n雪")
        XCTAssertEqual(target.sessions[0].note, "\t=SUM(1,2)")
        XCTAssertEqual(target.sessions[0].resumedPauses, 4)
        XCTAssertEqual(target.sessions[0].localMood, 8)
        XCTAssertEqual(target.sessions[0].insightSubject, "Study")
        XCTAssertEqual(target.sessions[0].title, source.sessions[0].title)
        XCTAssertEqual(target.sessions[1].note, "@danger")
        let replay = try JournalRecovery(file, current: target)
        XCTAssertEqual(replay.skipped, 2)
        XCTAssertEqual(replay.result, target)
        XCTAssertEqual(try JournalRecovery(file, current: source).skipped, 2)
        XCTAssertThrowsError(try JournalRecovery(file.dropLast(5), current: target))
    }

    func testPhoneBackupInDesktopImporterPointsToReviewWithoutChangingJournal() throws {
        var journal = Journal()
        let data = try JournalExportFormat.journal.data(from: example(), at: now)
        XCTAssertThrowsError(try journal.importDesktop(data)) { error in
            guard case BackupError.phoneJournal = error else { return XCTFail("Unexpected error") }
        }
        XCTAssertEqual(journal, Journal())
    }

    func testDesktopDatesAndOptionalMetricsRemainSafeForPhoneRecovery() throws {
        var journal = example()
        let original = journal
        for start in ["1e30", "-1e30", "9000"] {
            let invalid = """
            {"version":3,"dailyItems":[],"sessions":[{"id":"bad","task":"Read","startedAt":\(start),"endedAt":8000,"durationSeconds":3}]}
            """
            XCTAssertThrowsError(try journal.importDesktop(Data(invalid.utf8)))
            XCTAssertEqual(journal, original)
        }
        let desktop = """
        {"version":3,"dailyItems":[],"sessions":[{"id":"safe","task":"Read","startedAt":5000,"durationSeconds":3,"targetSeconds":9223372036854775807,"interruptions":9223372036854775807}]}
        """
        _ = try journal.importDesktop(Data(desktop.utf8))
        XCTAssertNil(journal.sessions.last?.targetSeconds)
        XCTAssertNil(journal.sessions.last?.desktopContext?.interruptions)
        let backup = try JournalExportFormat.journal.data(from: journal, at: now)
        XCTAssertEqual(try JournalRecovery(backup, current: Journal()).sessionCount, 3)
        journal.sessions[0].startedAt = Date(timeIntervalSince1970: 1e25)
        let csv = try JournalExportFormat.sessions.data(from: Journal(sessions: [journal.sessions.last!]), at: now)
        XCTAssertEqual(try JournalRecovery(csv, current: journal).skipped, 1)
    }

    func testRestoreRejectsUnknownVersionsAndOutOfRangeMetrics() throws {
        var original = example()
        let file = try JournalExportFormat.journal.data(from: original, at: now)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
        json["version"] = 999
        let changed = try JSONSerialization.data(withJSONObject: json)
        XCTAssertThrowsError(try JournalRecovery(changed, current: Journal()))
        original.sessions[0].seconds = Int.max
        let data = try JournalExportFormat.journal.data(from: original, at: now)
        XCTAssertThrowsError(try JournalRecovery(data, current: Journal()))
    }
}

#if canImport(CryptoKit) && canImport(CommonCrypto)
extension JournalExportTests {
    func testLockedJournalRoundTripAndTampering() throws {
        let password = "apple tree snow 雪"
        let source = example()
        let data = try LockedJournal.backup(source, password: password, at: now)
        let second = try LockedJournal.backup(source, password: password, at: now)
        XCTAssertNotEqual(data, second)
        XCTAssertNil(data.range(of: Data("Footnotes".utf8)))
        let box = try XCTUnwrap(LockedJournal.recognize(data))
        let plain = try box.unlock(password)
        XCTAssertNil(LockedJournal.recognize(plain))
        let preview = try JournalRecovery(plain, current: Journal())
        XCTAssertEqual(preview.result.tasks, source.tasks)
        XCTAssertEqual(preview.result.sessions, source.sessions)
        XCTAssertThrowsError(try box.unlock("different password"))
        XCTAssertThrowsError(try LockedJournal.backup(source, password: "short", at: now))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var ciphertext = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(object["sealed"] as? String)))
        ciphertext[15] ^= 1
        object["sealed"] = ciphertext.base64EncodedString()
        let corrupt = try XCTUnwrap(LockedJournal.recognize(JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try corrupt.unlock(password))
    }
}
#endif

extension JournalExportTests {
    func testReadableButInconsistentJournalPreservesOriginalFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = JournalFile(url: dir.appendingPathComponent("journal.json"))
        var live = Journal()
        live.addTask(title: "Write", minutes: 25, steps: [], startImmediately: true, now: now)
        try file.store(live)
        XCTAssertEqual(try file.load(), live)
        var invalid = live
        invalid.active?.clock = .paused(remaining: .greatestFiniteMagnitude)
        var duplicate = example()
        duplicate.sessions.append(duplicate.sessions[0])
        var badCount = example()
        badCount.sessions[0].seconds = Int.max
        for damaged in [invalid, duplicate, badCount] {
            try file.store(damaged)
            let bytes = try Data(contentsOf: file.url)
            XCTAssertThrowsError(try file.load()) { error in
                guard case JournalFile.ReadIssue.damaged(let copy) = error else { return XCTFail("Expected recovery") }
                XCTAssertEqual(copy, bytes)
            }
            XCTAssertEqual(try Data(contentsOf: file.url), bytes)
        }
    }

    func testClockMovingBackwardKeepsSavedSessionRestorable() throws {
        var book = Journal()
        book.addTask(title: "Read", minutes: 1, steps: [], startImmediately: true, now: now)
        let earlier = now.addingTimeInterval(-1800)
        book.finish(at: earlier)
        book.save(sessionID: try XCTUnwrap(book.active?.id), note: "Kept", markDone: false, at: earlier)
        XCTAssertEqual(book.sessions.first?.seconds, 0)
        XCTAssertTrue(JournalRecovery.isConsistent(book))
        _ = try JournalRecovery(JournalExportFormat.journal.data(from: book, at: earlier), current: Journal())
    }
}

extension JournalExportTests {
    func testLongHistorySurvivesRelaunchAndRestoresWithoutDoubleCounting() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = JournalFile(url: directory.appendingPathComponent("journal.json"))
        var book = Journal()
        book.addTask(title: "Pilot", minutes: 25, steps: ["Verify"], startImmediately: true, now: now)
        for index in 1...10_000 {
            let start = now.addingTimeInterval(-Double(index * 28_800))
            book.sessions.append(FocusEntry(id: String(index), taskID: book.tasks[0].id, title: "Pilot",
                                            startedAt: start, endedAt: start.addingTimeInterval(900),
                                            seconds: 900, note: "Continue \(index)"))
        }
        try file.store(book)
        let reopened = try file.load()
        XCTAssertEqual(reopened, book)
        XCTAssertEqual(reopened.active?.remaining(at: now.addingTimeInterval(900)), 600)
        let bytes = try JournalExportFormat.journal.data(from: reopened, at: now.addingTimeInterval(900))
        let proposal = try JournalRecovery(bytes, current: Journal())
        XCTAssertEqual(proposal.result.sessions, book.sessions)
        XCTAssertEqual(proposal.result.active?.clock, .paused(remaining: 600))
        let report = FocusInsights(entries: proposal.result.sessions, period: .all, now: now,
                                   calendar: Calendar(identifier: .gregorian))
        XCTAssertEqual(report.seconds, 9_000_000)
        XCTAssertEqual(report.entries.count, 10_000)
    }
}

extension JournalExportTests {
    func testUpgradeFromOriginalNativeJournalThroughSaveAndRelaunch() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DeepUITests/Fixtures/native-journal-v1.json")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = JournalFile(url: dir.appendingPathComponent("journal.json"))
        try file.store(encoded: Data(contentsOf: source))
        var upgraded = try file.load()
        let previous = upgraded.sessions
        let id = try XCTUnwrap(upgraded.active?.id)
        XCTAssertEqual(upgraded.active?.clock, .paused(remaining: 1200))
        let start = try XCTUnwrap(upgraded.active?.startedAt).addingTimeInterval(1000)
        upgraded.pauseOrResume(at: start)
        try file.store(upgraded)
        var resumed = try file.load()
        let end = start.addingTimeInterval(1200)
        resumed.save(sessionID: id, note: "Second session", markDone: false, at: end)
        try file.store(resumed)
        let finished = try file.load()
        XCTAssertNil(finished.active)
        XCTAssertEqual(Array(finished.sessions.dropLast()), previous)
        XCTAssertEqual(finished.sessions.last?.seconds, 1500)
        XCTAssertEqual(finished.sessions.last?.note, "Second session")
    }
}
