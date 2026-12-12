import Foundation
import XCTest
@testable import DeepCore

final class OffTaskLedgerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var ledger: OffTaskLedger { OffTaskLedger(directory: directory) }
    private let owner = OffTaskLedger.prefix + "a"

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    private func arm(_ id: String, _ owner: String, after seconds: Double = 0) throws {
        let date = start.addingTimeInterval(seconds)
        try ledger.start(sessionID: id, segment: .init(owner: owner, selectionID: "v", start: date,
                                                       deadline: date.addingTimeInterval(1200)))
    }

    func testThresholdsRespectTimerAndBoundEventCount() {
        XCTAssertEqual(OffTaskLedger.thresholds(seconds: 59), [])
        XCTAssertEqual(OffTaskLedger.thresholds(seconds: 299), [1, 2, 3, 4])
        for minutes in 1...720 {
            let levels = OffTaskLedger.thresholds(seconds: Double(minutes * 60))
            XCTAssertEqual(levels, Set(levels).sorted())
            XCTAssertEqual(levels.first, 1)
            XCTAssertEqual(levels.last, minutes)
            XCTAssertLessThanOrEqual(levels.count, 20)
        }
    }

    func testCallbacksAreCumulativeAndRejectPriorUsageStaleEventsAndLateReports() throws {
        XCTAssertNil(try ledger.snapshot())
        try arm("paper", owner)
        for label in ["0", "-1", "9", "other", "99999999999999"] {
            try ledger.record(owner: owner, event: label, at: start.addingTimeInterval(90))
        }
        XCTAssertEqual(try ledger.snapshot()?.minutes, 0)
        for label in ["1", "4", "4", "3"] {
            try ledger.record(owner: owner, event: label, at: start.addingTimeInterval(300))
        }
        try ledger.record(owner: "old", event: "6", at: start.addingTimeInterval(600))
        try ledger.record(owner: owner, event: "7", at: start.addingTimeInterval(1201))
        XCTAssertEqual(try ledger.snapshot()?.minutes, 4)
    }

    func testPauseResumeSelectionReplacementAndColdLaunchRetainOnlyThisSessionsMinutes() throws {
        try arm("paper", owner)
        try ledger.record(owner: owner, event: "2", at: start.addingTimeInterval(130))
        try ledger.stop(keeping: "paper")
        try ledger.record(owner: owner, event: "4", at: start.addingTimeInterval(310))
        XCTAssertNil(try ledger.snapshot()?.segment)
        let second = OffTaskLedger.prefix + "b"
        try arm("paper", second, after: 340)
        try ledger.record(owner: owner, event: "5", at: start.addingTimeInterval(500))
        try ledger.record(owner: second, event: "1", at: start.addingTimeInterval(410))
        try arm("paper", OffTaskLedger.prefix + "c", after: 600)
        let restored = OffTaskLedger(directory: directory)
        XCTAssertEqual(try restored.snapshot()?.minutes, 3)
        try arm("different", OffTaskLedger.prefix + "d", after: 800)
        XCTAssertEqual(try restored.snapshot()?.minutes, 0)
        try restored.stop(keeping: nil)
        XCTAssertNil(try ledger.snapshot())
    }

    func testJournalKeepsReportedMinimumSeparateFromTimerAndPrivateInInsights() throws {
        var journal = Journal()
        journal.tasks = ["paper", "book"].map {
            FocusTask(id: $0, title: $0, day: Journal.dayKey(start), minutes: 25, steps: [], done: false)
        }
        journal.begin(taskID: "paper", at: start)
        let id = try XCTUnwrap(journal.active?.id)
        try arm(id, owner)
        try ledger.record(owner: owner, event: "3", at: start.addingTimeInterval(200))
        journal.switchTask(to: "book", note: "", at: start.addingTimeInterval(600))
        journal.attachOffTaskTime(try ledger.snapshot(), to: id)
        let next = try XCTUnwrap(journal.active?.id)
        journal.save(sessionID: next, note: "", markDone: false, at: start.addingTimeInterval(2200))
        journal.attachOffTaskTime(try ledger.snapshot(), to: next)
        let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        XCTAssertEqual(restored.sessions.map(\.offTaskMinutes), [3, nil])
        let report = FocusInsights(entries: restored.sessions, period: .week,
                                   now: start.addingTimeInterval(3600), calendar: .current)
        XCTAssertEqual(report.trackedEntries.map(\.id), [id])
        XCTAssertEqual(report.offTaskMinutes, 3)
        XCTAssertEqual(report.seconds, 2100)
        let summary = FocusShareReport(report, calendar: .current, formatDuration: String.init).summary
        XCTAssertFalse(summary.localizedCaseInsensitiveContains("off task"))
        XCTAssertFalse(summary.localizedCaseInsensitiveContains("off-task"))
    }

    func testZeroIsDistinctFromUnmeasuredAndOlderEntriesAreOutsideTheRange() {
        var journal = Journal()
        journal.sessions = [0, 1, 12].map { offset in
            let date = start.addingTimeInterval(-Double(offset) * 86400)
            return FocusEntry(id: String(offset), title: "Work", startedAt: date,
                              endedAt: date.addingTimeInterval(300), seconds: 300)
        }
        for id in ["0", "12"] {
            journal.attachOffTaskTime(.init(sessionID: id, carriedMinutes: id == "0" ? 0 : 9), to: id)
        }
        XCTAssertEqual(journal.sessions.map(\.offTaskMinutes), [0, nil, 5])
        let report = FocusInsights(entries: journal.sessions, period: .week,
                                   now: start.addingTimeInterval(360), calendar: .current)
        XCTAssertEqual(report.trackedEntries.map(\.id), ["0"])
        XCTAssertEqual(report.offTaskMinutes, 0)
    }
}
