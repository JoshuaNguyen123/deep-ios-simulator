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
