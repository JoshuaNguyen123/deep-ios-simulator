import Foundation
import XCTest
@testable import DeepCore

final class FocusQualityTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private func block(_ day: Int, _ hour: Int, seconds: Int = 1800, count: Int? = nil, mood: Int? = nil) -> FocusEntry {
        let start = date(day, hour)
        var entry = FocusEntry(id: "\(day)-\(hour)", taskID: nil, title: "Private", startedAt: start,
                               endedAt: start.addingTimeInterval(Double(seconds)), seconds: seconds, note: nil)
        if count != nil || mood != nil { entry.desktopContext = DesktopSessionContext(mood: mood, interruptions: count) }
        return entry
    }

    func testWhatWorksUsesEligibleHoursAndPreviousPeriodOnly() throws {
        let recent = (6...10).flatMap { [block($0, 9, count: 0, mood: 8), block($0, 17, seconds: 3600, count: 2, mood: 6)] }
        let prior = (1...5).map { block($0, 11, count: 1) }
        let other = [block(7, 3, seconds: 299, count: 100), block(7, 14), block(13, 10, count: 4)]
        let report = FocusInsights(entries: prior + recent + other, period: .week, now: date(12, 15), calendar: calendar)
        let quality = try XCTUnwrap(report.desktopPatterns?.quality)
        XCTAssertEqual(quality.current.samples.count, 10)
        XCTAssertEqual(quality.uninterrupted.count, 5)
        XCTAssertEqual(quality.current.rate, 10 / 7.5, accuracy: 0.001)
        XCTAssertEqual(quality.previousRate, 2)
        XCTAssertEqual(quality.longest?.seconds, 1800)
        XCTAssertEqual(quality.bestPart?.0, .morning)
        XCTAssertEqual(quality.bestLength?.0, .halfHour)
        XCTAssertEqual(quality.bestPart?.1.samples.map(\.entry.id), quality.uninterrupted.map(\.id))
        XCTAssertEqual(report.moodTrend?.highest?.part, .morning)
        XCTAssertEqual(report.moodTrend?.highest?.overall, 7)
        XCTAssertNil(report.phoneQuality)
        let all = FocusInsights(entries: prior + recent, period: .all, now: date(12, 15), calendar: calendar)
        XCTAssertNil(all.desktopPatterns?.quality?.previousRate)
    }

    func testAvoidsWeakComparisonsAndCountsOnlyRealZeroes() throws {
        let fewHours = (1...5).flatMap { [block($0, 5, seconds: 600, count: 0, mood: 7), block($0, 12, count: 2, mood: 7)] }
        let quality = try XCTUnwrap(FocusQuality(source: .desktop, selected: fewHours, previous: Array(fewHours.prefix(4)), calendar: calendar))
        XCTAssertNil(quality.previousRate)
        XCTAssertNil(quality.bestPart)
        XCTAssertNil(quality.bestLength)
        XCTAssertNil(MoodTrend(fewHours, calendar: calendar)?.highest)
        let fewEvents = (1...5).flatMap { [block($0, 5, count: 0), block($0, 12, count: $0 == 5 ? 0 : 1)] }
        XCTAssertNil(FocusQuality(source: .desktop, selected: fewEvents, previous: [], calendar: calendar)?.bestPart)
        let missing = (1...5).map { block($0, 8, count: $0 == 5 ? nil : 0, mood: 8) }
        XCTAssertNil(FocusQuality(source: .desktop, selected: missing, previous: [], calendar: calendar))
        XCTAssertNil(FocusQuality(source: .desktop, selected: fewHours, previous: fewHours, calendar: calendar)?.previousRate)
        XCTAssertEqual(LengthBand(seconds: 2669), .halfHour)
        XCTAssertEqual(LengthBand(seconds: 2670), .threeQuarters)
        XCTAssertEqual(DayPart(hour: 22), .night)
        XCTAssertEqual(DayPart(hour: 4), .night)
    }

    func testHeatmapAdjustmentSkipsEmptyHoursAndWrapsInBothDirections() throws {
        let report = FocusInsights(entries: [block(7, 23), block(8, 8), block(8, 15)],
                                   period: .week, now: date(10, 18), calendar: calendar)
        let next = try XCTUnwrap(report.adjacentFocusHour(weekday: 6, hour: 23, forward: true))
        XCTAssertEqual(next.weekday, 0)
        XCTAssertEqual(next.hour, 8)
        XCTAssertEqual(report.adjacentFocusHour(weekday: 0, hour: 8, forward: false)?.weekday, 6)
        XCTAssertEqual(report.adjacentFocusHour(weekday: 0, hour: 10, forward: true)?.hour, 15)
        let single = FocusInsights(entries: [block(8, 8)], period: .week, now: date(10, 18), calendar: calendar)
        XCTAssertNil(single.adjacentFocusHour(weekday: 0, hour: 8, forward: true))
        let empty = FocusInsights(entries: [], period: .week, now: date(10, 18), calendar: calendar)
        XCTAssertNil(empty.adjacentFocusHour(weekday: 1, hour: 7, forward: false))
    }

    func testTimerCountsOnlyGapsBetweenVerifiedStretches() throws {
        var entries = (6...10).map { day -> FocusEntry in
            var e = block(day, 9)
            let middle = e.startedAt.addingTimeInterval(900)
            let restart = middle.addingTimeInterval(day == 10 ? 0 : 60)
            e.endedAt = restart.addingTimeInterval(900)
            e.runs = [FocusRun(start: e.startedAt, end: middle), FocusRun(start: restart, end: e.endedAt)]
            return e
        }
        var corrupt = block(11, 9)
        corrupt.runs = entries.first?.runs
        entries += [corrupt, block(7, 15, count: 10)]
        let report = FocusInsights(entries: entries, period: .week, now: date(12, 20), calendar: calendar)
        let phone = try XCTUnwrap(report.phoneQuality)
        XCTAssertEqual(phone.uninterrupted.map(\.id), ["10-9"])
        XCTAssertEqual(phone.current.rate, 1.6)
        XCTAssertEqual(report.timerSessionCount, 5)
        XCTAssertNil(report.desktopPatterns)
        let peak = report.peakCell(firstWeekday: 2)
        XCTAssertEqual(peak.hour, 9)
        XCTAssertEqual(peak.weekday, 1)
        XCTAssertEqual(report.bestWeekday, 6)
        XCTAssertEqual(report.contributions(duringHour: 9, weekday: peak.weekday).map(\.entry.id), ["9-9"])
    }

    func testSevenLocalDaysAcrossSpringForwardWeightRatingsAndIgnoreMissingDays() throws {
        let entries = [block(4, 8, mood: 1), block(5, 9, mood: 7), block(5, 13, mood: 9), block(7, 9),
                       block(11, 18, mood: 5), block(19, 10, mood: 10)]
        let trend = try XCTUnwrap(MoodTrend(entries, calendar: calendar))
        XCTAssertEqual(trend.days.map(\.count), [1, 3, 3, 1])
        XCTAssertEqual(trend.days.map(\.id), [4, 5, 11, 19].map { date($0, 0) })
        XCTAssertEqual(trend.days[2].average, 7)
        XCTAssertEqual(trend.days.last?.average, 10)
        XCTAssertEqual(trend.average, 6.4)
        XCTAssertNil(MoodTrend([], calendar: calendar))
        let week = FocusInsights(entries: entries, period: .week, now: date(12, 12), calendar: calendar)
        XCTAssertEqual(week.moodTrend?.days.first?.average, 5)
    }

    func testRatingSavedOnPhoneAndEditedWithoutOverwritingOriginalOrSharing() throws {
        var journal = Journal()
        journal.tasks = [FocusTask(id: "t", title: "Private", day: Journal.dayKey(date(9, 9)), minutes: 30, steps: [], done: false)]
        journal.begin(taskID: "t", at: date(9, 9))
        let id = try XCTUnwrap(journal.active?.id)
        journal.save(sessionID: id, note: "Private", markDone: false, mood: 8, at: date(9, 10))
        journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        XCTAssertEqual(journal.sessions.first?.moodRating, 8)
        journal.updateMood(id: id, rating: 11)
        XCTAssertEqual(journal.sessions.first?.moodRating, 8)
        journal.sessions.append(block(9, 12, count: 3, mood: 4))
        journal.updateMood(id: "9-12", rating: 10)
        let report = FocusInsights(entries: journal.sessions, period: .week, now: date(12, 12), calendar: calendar)
        XCTAssertEqual(report.moodTrend?.average, 9)
        journal.updateMood(id: "9-12", rating: nil)
        XCTAssertEqual(journal.sessions.last?.moodRating, 4)
        XCTAssertEqual(journal.sessions.last?.desktopContext?.interruptions, 3)
        let share = FocusShareReport(report, calendar: calendar, formatDuration: String.init)
        XCTAssertFalse(share.summary.localizedCaseInsensitiveContains("mood"))
        XCTAssertFalse(share.summary.contains("Private"))
    }
}
