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
