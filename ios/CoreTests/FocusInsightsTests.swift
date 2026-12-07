import Foundation
import XCTest
@testable import DeepCore

final class FocusInsightsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func entry(_ id: String, _ start: String, _ seconds: Int, wall: Int? = nil) -> FocusEntry {
        let date = at(start)
        return FocusEntry(id: id, taskID: id, title: "Same title", startedAt: date,
                          endedAt: date.addingTimeInterval(Double(wall ?? seconds)), seconds: seconds)
    }

    func testRangeComparisonAndGroupsUseRecordedSecondsAndTaskIdentity() {
        let now = at("2026-03-12T21:00:00Z")
        var a = entry("one", "2026-03-06T05:00:00Z", 600)
        a.targetSeconds = 625
        a.subject = "History"
        let b = entry("two", "2026-03-12T18:00:00Z", 1200)
        let prior = entry("three", "2026-03-06T04:59:59Z", 300)
        let later = entry("four", "2026-03-12T22:00:00Z", 100)
        let zero = entry("zero", "2026-03-11T12:00:00Z", 0)
        let report = FocusInsights(entries: [b, prior, later, a, zero], period: .week, now: now, calendar: calendar)
        XCTAssertEqual(report.seconds, 1800)
        XCTAssertEqual(report.previousSeconds, 300)
        XCTAssertEqual(report.buckets.count, 7)
        XCTAssertEqual(report.buckets.map(\.seconds).reduce(0, +), report.seconds)
        let grouped = Dictionary(grouping: [b, prior, later, a, zero]) { calendar.startOfDay(for: $0.startedAt) }
        XCTAssertEqual(DailyFocusTotal.lastSevenDays(ending: now, calendar: calendar, entriesByDay: grouped)
            .map(\.seconds).reduce(0, +), report.seconds)
        XCTAssertEqual(report.activeDays, 2)
        XCTAssertEqual(report.dayCount, 7)
        XCTAssertEqual(report.tasks.map(\.seconds), [1200, 600])
        XCTAssertEqual(report.subjects.map(\.name), ["No subject", "History"])
        XCTAssertEqual(report.knownTargets, 1)
        XCTAssertEqual(report.reachedTarget, 1)
        XCTAssertEqual(report.perActiveDay, 900)
        XCTAssertEqual(report.longest, 1200)
    }

    func testClockPatternsConserveFocusAcrossBothDaylightSavingTransitionsAndPauses() {
        for (start, expected) in [("2026-03-08T06:30:00Z", [1: 900, 3: 1800, 4: 900]),
                                  ("2026-11-01T05:30:00Z", [1: 2700, 2: 900])] {
            let block = entry("a", start, 3600, wall: 7200)
            let report = FocusInsights(entries: [block], period: .week, now: block.endedAt, calendar: calendar)
            XCTAssertEqual(report.hourly.reduce(0, +), 3600)
            for (hour, seconds) in expected { XCTAssertEqual(report.hourly[hour], seconds) }
            XCTAssertEqual(report.hoursByWeekday[0], report.hourly)
            XCTAssertEqual(report.weekdayAverages[0], 3600)
        }
    }

    func testTypicalDayUsesDailyMediansAndWaitsForEnoughHistory() {
        let entries = [entry("a", "2026-03-09T13:00:00Z", 3600), entry("b", "2026-03-09T18:00:00Z", 1800),
                       entry("c", "2026-03-10T13:00:00Z", 3600), entry("d", "2026-03-10T19:00:00Z", 1800),
                       entry("e", "2026-03-11T16:00:00Z", 600)]
        let now = at("2026-03-12T21:00:00Z")
        let report = FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        XCTAssertEqual(report.peakHour, 9)
        XCTAssertEqual(report.typicalStart, 9 * 60)
        XCTAssertEqual(report.typicalEnd, 14 * 60 + 30)
        let small = FocusInsights(entries: Array(entries.prefix(4)), period: .week, now: now, calendar: calendar)
        XCTAssertNil(small.typicalStart)
        XCTAssertNil(small.peakHour)
    }

    func testYearComparisonStopsAtEquivalentDateAndAllTimeUsesAppropriateBuckets() {
        let entries = [entry("a", "2025-03-10T14:00:00Z", 600),
                       entry("b", "2025-04-01T14:00:00Z", 1200),
                       entry("c", "2026-03-10T14:00:00Z", 900)]
        let now = at("2026-03-12T21:00:00Z")
        let report = FocusInsights(entries: entries, period: .year(2026), now: now, calendar: calendar)
        XCTAssertEqual(report.previousSeconds, 600)
        XCTAssertEqual(report.seconds, 900)
        XCTAssertEqual(report.buckets.count, 3)
        XCTAssertEqual(report.bucketUnit, .month)
        let all = FocusInsights(entries: entries, period: .all, now: now, calendar: calendar)
        XCTAssertNil(all.previousSeconds)
        XCTAssertEqual(all.seconds, 2700)
        XCTAssertEqual(all.buckets.count, 13)
        XCTAssertEqual(FocusInsights(entries: [], period: .quarter, now: now, calendar: calendar).activeDays, 0)
    }

    func testNativeAndOlderSessionsUseDesktopSubjectsAndKeepRecordedLabels() throws {
        let now = at("2026-03-12T21:00:00Z")
        let task = FocusTask(id: "a", title: "Writing — First chapter", minutes: 25, steps: [], done: false)
        let focus = ActiveFocus(task: task, now: now.addingTimeInterval(-600))
        let saved = focus.entry(at: now, note: "Private pickup")
        XCTAssertEqual(saved.subject, "Writing")
        var legacy = entry("b", "2026-03-11T12:00:00Z", 300)
        legacy.title = "writing  -  Line-edit the draft"
        var tagged = entry("c", "2026-03-10T12:00:00Z", 120)
        tagged.title = "Writing – Bibliography"
        tagged.subject = " Research "
        let untagged = entry("d", "2026-03-09T12:00:00Z", 60)
        let report = FocusInsights(entries: [saved, legacy, tagged, untagged], period: .week, now: now, calendar: calendar)
        XCTAssertEqual(report.subjects.map(\.name), ["Writing", "Research", "No subject"])
        XCTAssertEqual(report.subjects.map(\.seconds), [900, 120, 60])
        XCTAssertEqual(report.subjects.first?.entries.map(\.id), [saved.id, legacy.id])
        XCTAssertNil(legacy.subject)
        XCTAssertNil(FocusEntry.subject(in: "Line-edit a chapter"))
        XCTAssertNil(FocusEntry.subject(in: String(repeating: "a", count: 49) + " — Task"))
        XCTAssertEqual(FocusEntry.subject(in: "Graph theory – Trees - Notes"), "Graph theory")
        XCTAssertTrue(FocusInsights(entries: [untagged], period: .week, now: now, calendar: calendar).subjects.isEmpty)
    }

    func testShareReportKeepsExactDatesAndAggregatesWithoutJournalText() {
        let now = at("2026-03-12T21:00:00Z")
        var block = entry("private-id", "2026-03-10T09:00:00Z", 1500)
        block.title = "Private course — Private chapter"
        block.subject = "Private subject"
        block.note = "Private pickup note"
        block.targetSeconds = 1500
        let report = FocusShareReport(FocusInsights(entries: [block], period: .week, now: now, calendar: calendar),
                                     calendar: calendar)
        XCTAssertEqual(report.fileName, "Deep-2026-03-06-2026-03-12.png")
        XCTAssertEqual(report.totals, [0, 0, 0, 0, 1500, 0, 0])
        XCTAssertEqual(report.seconds, report.totals.reduce(0, +))
        XCTAssertEqual(report.sessions, 1)
        XCTAssertEqual(report.activeDays, 1)
        XCTAssertEqual(report.dayCount, 7)
        XCTAssertTrue(report.summary.contains("Ran to target · 1 of 1"))
        XCTAssertFalse(report.summary.localizedCaseInsensitiveContains("private"))
    }

    func testReimportEnrichesOldHistoryWithoutOverwritingEditedNotes() throws {
        let backup = Data(#"{"version":3,"dailyItems":[],"sessions":[{"id":"a","task":"Research","startedAt":1741615200000,"durationSeconds":600,"targetSeconds":900,"subject":" History ","notes":"Original"}]}"#.utf8)
        var journal = Journal()
        _ = try journal.importDesktop(backup)
        journal.sessions[0].targetSeconds = nil
        journal.sessions[0].subject = nil
        journal.sessions[0].note = "My edit"
        XCTAssertEqual(try journal.importDesktop(backup).sessions, 0)
        XCTAssertEqual(journal.sessions[0].targetSeconds, 900)
        XCTAssertEqual(journal.sessions[0].subject, "History")
        XCTAssertEqual(journal.sessions[0].note, "My edit")
    }
}
