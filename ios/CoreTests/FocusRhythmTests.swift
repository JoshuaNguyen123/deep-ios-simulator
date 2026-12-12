import Foundation
import XCTest
@testable import DeepCore

final class FocusRhythmTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func block(_ day: Int, _ hour: Int, _ minutes: Int = 25, minute: Int = 0) -> FocusEntry {
        let start = at(day, hour, minute)
        return FocusEntry(id: UUID().uuidString, title: "Chapter", startedAt: start,
                          endedAt: start.addingTimeInterval(Double(minutes * 60)), seconds: minutes * 60)
    }

    func testRegularWindowRewardsSeparateDaysAndHoldsBackSparseSuggestions() {
        let a = [block(2, 9), block(3, 10), block(4, 9), block(5, 14, 300)]
        let b = [block(6, 15, 280), block(6, 15), block(7, 15, 14)]
        XCTAssertNil(FocusRhythm(entries: a, calendar: calendar).suggestedHour)
        XCTAssertNil(FocusRhythm(entries: b + [block(6, 15), block(6, 14)], calendar: calendar).suggestedHour)
        let report = FocusRhythm(entries: a + b, calendar: calendar)
        XCTAssertEqual(report.suggestedHour, 9)
        XCTAssertEqual(report.windows[9].regularDays, 3)
        XCTAssertEqual(report.windows[14].regularDays, 2)
        XCTAssertEqual(report.startsByQuarter.reduce(0, +), 7)
        XCTAssertEqual(report.compare(hour: 9).inside.entries.count, 3)
        XCTAssertEqual(report.compare(hour: 9).outside.entries.count, 4)
    }

    func testSpanningMidnightUsesOpeningDateAndExcludesTheEnd() {
        let entries = [block(6, 23, minute: 55), block(7, 0, minute: 20), block(7, 1), block(7, 23), block(9, 0)]
        let report = FocusRhythm(entries: entries, calendar: calendar)
        XCTAssertEqual(report.suggestedHour, 23)
        XCTAssertEqual(report.windows[23].regularDays, 3)
        XCTAssertEqual(report.windows[23].seconds, 4 * 1500)
        XCTAssertEqual(report.startsByQuarter[95], 1)
        XCTAssertEqual(report.startsByQuarter[1], 1)
        XCTAssertEqual(report.compare(hour: 23).outside.entries.map(\.id), [entries[2].id])
    }

    func testComparisonOnlyUsesKnownRatingsTargetsAndRecordedPauses() {
        var a = block(5, 8, 15)
        a.targetSeconds = 930
        a.localMood = 7
        a.runs = [FocusRun(start: a.startedAt, end: a.endedAt)]
        var b = block(5, 9, 45)
        b.desktopContext = DesktopSessionContext(mood: 9, interruptions: 0)
        let report = FocusRhythm(entries: [a, b, block(5, 11)], calendar: calendar)
        let sample = report.compare(hour: 8).inside
        XCTAssertEqual(sample.medianSeconds, 1800)
        XCTAssertEqual(sample.reached, 1)
        XCTAssertEqual(sample.targets, 1)
        XCTAssertEqual(sample.withoutPauses, 1)
        XCTAssertEqual(sample.pauseCounts, 1)
        XCTAssertEqual(sample.mood, 8)
        XCTAssertNil(report.compare(hour: 3).inside.medianSeconds)
        XCTAssertNil(report.compare(hour: 3).inside.mood)
    }

    func testScreenTimeComparesOnlyMeasuredSessionsOfFiveMinutesOrMore() {
        var samples = [block(1, 9, 4), block(2, 9, 5), block(3, 9), block(4, 10), block(5, 14), block(6, 15)]
        samples[0].offTaskMinutes = 1
        samples[1].offTaskMinutes = 0
        samples[2].offTaskMinutes = 2
        samples[4].offTaskMinutes = 1
        samples[5].offTaskMinutes = -1
        let comparison = FocusRhythm(entries: samples, calendar: calendar).compare(hour: 9)
        XCTAssertEqual(comparison.inside.tracked, 2)
        XCTAssertEqual(comparison.inside.reportedOffTask, 1)
        XCTAssertEqual(comparison.outside.tracked, 1)
        XCTAssertEqual(comparison.outside.reportedOffTask, 1)
    }

    func testTrialUsesNextFullWindowAndComparesSameLocalDaysAcrossDST() throws {
        let trial = WindowTrial(hour: 9, now: at(5, 9, 5), calendar: calendar)
        XCTAssertEqual(trial.firstDay, at(6, 0))
        let entries = [block(1, 9), block(5, 9), block(6, 8), block(6, 9, 14),
                       block(7, 9, 15), block(7, 10), block(8, 9), block(10, 11), block(12, 10), block(13, 9)]
        let partial = trial.progress(entries: entries, now: at(8, 10))
        XCTAssertEqual(partial.completed, 2)
        XCTAssertEqual(partial.previous, 2)
        XCTAssertEqual(partial.currentIndex, 2)
        XCTAssertEqual(partial.days, (6...12).map { at($0, 0) })
        XCTAssertFalse(partial.finished)
        let result = trial.progress(entries: entries, now: at(14, 0))
        XCTAssertEqual(result.seconds, [0, 2400, 1500, 0, 0, 0, 1500])
        XCTAssertEqual(result.completed, 3)
        XCTAssertTrue(result.finished)
        var journal = Journal()
        journal.windowTrial = trial
        let data = try JSONEncoder().encode(journal)
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: data).windowTrial, trial)
        journal.windowTrial = nil
        let legacy = try JSONEncoder().encode(journal)
        XCTAssertNil(try JSONDecoder().decode(Journal.self, from: legacy).windowTrial)
    }

    func testOvernightTrialEndsAtOneAndRetainsOriginalZone() {
        let trial = WindowTrial(hour: 23, now: at(3, 18), calendar: calendar)
        let entries = [block(3, 0), block(3, 23), block(4, 0), block(10, 0), block(10, 1)]
        let progress = trial.progress(entries: entries, now: at(10, 0, 45))
        XCTAssertEqual(progress.previous, 1)
        XCTAssertEqual(progress.completed, 2)
        XCTAssertEqual(progress.currentIndex, 6)
        XCTAssertFalse(progress.finished)
        XCTAssertTrue(trial.progress(entries: entries, now: at(10, 1)).finished)
        let late = WindowTrial(hour: 22, now: at(3, 18), calendar: calendar)
        XCTAssertTrue(late.progress(entries: entries, now: at(10, 0)).finished)
    }

    func testWeekComparisonAlignsLocalDatesAndExcludesFutureStarts() {
        let report = FocusInsights(entries: [block(1, 12), block(5, 17), block(8, 12), block(14, 18)],
                                   period: .week, now: at(14, 12), calendar: calendar)
        XCTAssertEqual(report.previousWeek, [1500, 0, 0, 0, 1500, 0, 0])
        XCTAssertEqual(report.previousSeconds, report.previousWeek?.reduce(0, +))
        XCTAssertEqual(report.rhythm.windows[12].starts, 1)
        XCTAssertEqual(report.rhythm.startsByQuarter.reduce(0, +), 1)
    }
}
