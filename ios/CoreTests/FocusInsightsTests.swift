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


    func testSubjectChartTotalsSelectionAndEmptyDays() throws {
        var a = entry("a", "2026-03-08T04:45:00Z", 1200, wall: 2000)
        a.subject = "Field  studies"
        var b = entry("b", "2026-03-08T04:00:00Z", 600)
        b.subject = "FIELD studies"
        let c = entry("c", "2026-03-08T04:50:00Z", 180)
        var d = entry("d", "2026-03-08T10:00:00Z", 300)
        d.subject = "Field studies"
        let report = FocusInsights(entries: [a,b,c,d], period: .week, now: at("2026-03-12T21:00:00Z"), calendar: calendar)
        let timeline = SubjectTimeline(report: report, calendar: calendar)
        let id = "subject:field studies"
        XCTAssertEqual(timeline.columns.count, 7)
        XCTAssertEqual(timeline.value(subject: nil, column: nil), .init(seconds: 2280, sessions: 4))
        XCTAssertEqual(timeline.value(subject: id, column: nil), .init(seconds: 2100, sessions: 3))
        XCTAssertEqual(timeline.value(subject: id, column: 1), .init(seconds: 1800, sessions: 2))
        XCTAssertEqual(timeline.value(subject: "none", column: 1), .init(seconds: 180, sessions: 1))
        XCTAssertEqual(timeline.value(subject: nil, column: 1), .init(seconds: 1980, sessions: 3))
        XCTAssertEqual(timeline.columns[1].segments.map(\.start), [0, 1800])
        XCTAssertEqual(timeline.value(subject: id, column: 0), .init())
        let group = try XCTUnwrap(timeline.groups.first)
        XCTAssertEqual(timeline.sessions(in: group, column: 1, calendar: calendar).map(\.id), ["a", "b"])
        XCTAssertEqual(timeline.sessions(in: group, column: nil, calendar: calendar).count, 3)
    }

    func testSubjectChartUsesAdjacentLocalWeeksAcrossDST() {
        let entries = [entry("a", "2026-03-06T05:00:00Z", 60), entry("b", "2026-03-06T04:59:59Z", 300),
                       entry("c", "2026-02-25T05:00:00Z", 90), entry("zero", "2025-11-04T05:00:00Z", 0)]
        let report = FocusInsights(entries: entries, period: .week, now: at("2026-03-12T21:00:00Z"), calendar: calendar)
        let pages = (0...3).map { SubjectTimeline.page(current: report, history: entries, weeksBack: $0, calendar: calendar) }
        XCTAssertEqual(pages.map { $0.report.seconds }, [60, 300, 90, 0])
        XCTAssertEqual(pages.map(\.canGoBack), [true, true, false, false])
        XCTAssertEqual(pages[1].value(subject: "none", column: 6).seconds, 300)
        XCTAssertTrue(pages[3].groups.isEmpty)
        XCTAssertEqual(pages[3].columns.count, 7)
    }

    func testSubjectChartMatchesInsightsAtEveryPeriod() {
        let now = at("2026-03-12T21:00:00Z")
        let entries = ["2022-07-09T03:00:00Z","2026-02-11T16:00:00Z","2026-03-09T03:00:00Z","2026-03-13T04:00:00Z"]
            .enumerated().map { index, iso -> FocusEntry in
                var e = entry(String(index), iso, (index + 1) * 150)
                e.subject = "Subject \(index)"
                return e
            }
        for period in [InsightPeriod.week, .month, .quarter, .year(now), .all] {
            let report = FocusInsights(entries: entries, period: period, now: now, calendar: calendar)
            let timeline = SubjectTimeline(report: report, calendar: calendar)
            XCTAssertEqual(timeline.columns.map(\.date), report.buckets.map(\.date))
            for column in timeline.columns {
                XCTAssertEqual(column.segments.reduce(0) { $0 + $1.total.seconds }, column.total.seconds)
                XCTAssertEqual(column.segments.reduce(0) { $0 + $1.total.sessions }, column.total.sessions)
            }
            XCTAssertEqual(timeline.columns.reduce(0) { $0 + $1.total.seconds }, report.seconds)
        }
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
        XCTAssertEqual(report.latestSessionDate, b.startedAt)
    }

    func testOnlySameNamedTasksNeedContextAndKeepTheirOwnSourceSessions() {
        var essay = entry("a", "2026-04-01T12:00:00Z", 600)
        essay.subject = "Writing"
        var revision = entry("b", "2026-04-02T12:00:00Z", 900)
        revision.taskID = essay.taskID
        revision.subject = "writing"
        var study = entry("c", "2026-04-02T13:00:00Z", 600)
        study.title = "Same Title"
        study.subject = "Research"
        var distinct = entry("d", "2026-04-03T10:00:00Z", 300)
        distinct.title = "Book the library"
        distinct.subject = "Research"
        let now = at("2026-04-03T14:00:00Z")
        func report(_ entries: [FocusEntry]) -> FocusInsights {
            FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        }
        let initial = report([essay, revision, study, distinct])
        XCTAssertEqual(initial.tasks.map(\.taskContext), [.subject("writing"), .subject("Research"), nil])
        XCTAssertEqual(initial.tasks[0].entries.map(\.id), ["b", "a"])
        XCTAssertEqual(initial.tasks.map(\.seconds), [1500, 600, 300])
        XCTAssertTrue(initial.subjects.allSatisfy { $0.taskContext == nil })

        study.subject = "Writing"
        let shared = report([essay, revision, study])
        XCTAssertEqual(shared.tasks.map(\.taskContext), [.lastSession(revision.startedAt), .lastSession(study.startedAt)])
        essay.subject = "Research"
        study.subject = nil
        let mixed = report([essay, revision, study])
        XCTAssertEqual(mixed.tasks.map(\.taskContext), [.lastSession(revision.startedAt), .lastSession(study.startedAt)])
    }

    func testTaskPaceUsesFinishedPlansTheirOwnSessionsAndInclusiveTargetBoundaries() throws {
        let now = at("2026-04-03T14:00:00Z")
        let start = "2026-04-02T13:00:00Z"
        let durations = [300, 540, 600, 660, 1200, 1500]
        var tasks = durations.indices.map { index in
            FocusTask(id: "t\(index)", title: index < 2 ? "Revision" : "Task \(index)", day: "2026-04-02",
                      minutes: 10, steps: [], done: true)
        }
        var sessions = durations.enumerated().map { index, seconds in
            var session = entry("s\(index)", start, index == 0 ? 100 : seconds)
            session.taskID = "t\(index)"
            session.subject = [0, 2, 3].contains(index) ? "Writing" : "Research"
            return session
        }
        var earlier = entry("source", "2026-03-13T12:00:00Z", 200)
        earlier.taskID = "t0"
        earlier.subject = "Writing"
        earlier.note = "Recheck the first page."
        sessions.append(earlier)
        for id in ["open", "short", "routine", "earlier", "later", "unlinked"] {
            var task = FocusTask(id: id, title: "Revision", day: "2026-04-02", minutes: 10, steps: [], done: id != "open")
            if id == "routine" { task.routineID = "weekly" }
            if id == "earlier" { task.day = "2026-03-11" }
            if id == "later" { task.day = nil }
            tasks.append(task)
            var record = entry(id, start, id == "short" ? 299 : 1800)
            record.taskID = id == "unlinked" ? nil : id
            sessions.append(record)
        }
        var future = entry("future", "2026-04-03T17:00:00Z", 2400)
        future.taskID = "t0"
        sessions.append(future)
        let report = FocusInsights(entries: sessions, tasks: tasks, period: .week, now: now, calendar: calendar)
        let pace = try XCTUnwrap(report.taskPace)
        XCTAssertEqual(pace.samples.count, 6)
        XCTAssertEqual(pace.medianRatio, 1.05, accuracy: 0.00001)
        XCTAssertEqual([pace.underTarget, pace.nearTarget, pace.overTarget], [1, 3, 2])
        XCTAssertEqual(pace.subjects.map(\.name), ["Research", "Writing"])
        XCTAssertEqual(pace.subjects.map(\.medianRatio), [2, 1])
        XCTAssertEqual(pace.subjects.map { $0.samples.count }, [3, 3])
        let writing = try XCTUnwrap(pace.samples.first { $0.id == "t0" })
        XCTAssertEqual(writing.group.seconds, 300)
        XCTAssertEqual(writing.group.taskContext, .subject("Writing"))
        XCTAssertEqual(writing.group.entries.map(\.id), ["s0", "source"])
        XCTAssertEqual(writing.group.entries.last?.note, "Recheck the first page.")
        XCTAssertFalse(report.entries.contains { $0.id == "source" })
        XCTAssertNil(FocusInsights(entries: sessions, tasks: Array(tasks.prefix(4)), period: .week, now: now, calendar: calendar).taskPace)
        let five = FocusInsights(entries: sessions, tasks: Array(tasks.prefix(5)), period: .week, now: now, calendar: calendar)
        XCTAssertEqual(five.taskPace?.medianRatio, 1)
        XCTAssertEqual(five.taskPace?.subjects.count, 0)
    }

    func testRoutineMetadataOnReimportKeepsEditsAndAnInvalidBackupIsAtomic() throws {
        var journal = Journal()
        journal.tasks = [FocusTask(id: "ritual", title: "My revised title", day: "2026-04-01", minutes: 25,
                                   steps: [], done: true)]
        func backup(_ routine: String, sessions: String = "[]") -> Data {
            Data("""
            {"version":3,"dailyItems":[{"id":"ritual","title":"Previous name","day":"2026-04-01","routineId":\(routine)}],"sessions":\(sessions)}
            """.utf8)
        }
        XCTAssertThrowsError(try journal.importDesktop(backup(#""weekly""#, sessions: #"[{"id":"","task":"Bad","startedAt":1000,"durationSeconds":900}]"#)))
        XCTAssertNil(journal.tasks[0].routineID)
        XCTAssertFalse(try journal.importDesktop(backup("27")).hasChanges)
        let change = try journal.importDesktop(backup(#""weekly""#))
        XCTAssertEqual(change.updatedTasks, 1)
        XCTAssertEqual(change.message, "Updated desktop details for 1 saved task.")
        XCTAssertEqual(journal.tasks[0].title, "My revised title")
        XCTAssertEqual(journal.tasks[0].routineID, "weekly")
        XCTAssertFalse(try journal.importDesktop(backup(#""weekly""#)).hasChanges)
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal)), journal)
    }

    func testAllTimePaceIncludesTasksPlannedBeforeTheFirstFocusSession() {
        let now = at("2026-04-03T14:00:00Z")
        let tasks = (0..<5).map { i in
            FocusTask(id: "\(i)", title: "Project \(i)", day: "2026-02-01", minutes: 10, steps: [], done: true)
        }
        let entries = tasks.map { entry($0.id, "2026-04-01T12:00:00Z", 600) }
        XCTAssertNil(FocusInsights(entries: entries, tasks: tasks, period: .week, now: now, calendar: calendar).taskPace)
        let all = FocusInsights(entries: entries, tasks: tasks, period: .all, now: now, calendar: calendar)
        XCTAssertEqual(all.taskPace?.samples.count, 5)
        XCTAssertEqual(all.taskPace?.medianRatio, 1)
    }

    func testQuietPeriodCanLeadBackToTheLastRecordedSessionAcrossYears() {
        let now = at("2026-04-01T13:00:00Z")
        let prior = entry("prior", "2024-12-31T17:00:00Z", 1020)
        let earliest = entry("earlier", "2023-07-02T14:00:00Z", 600)
        let zero = entry("empty", "2026-03-30T12:00:00Z", 0)
        let future = entry("later", "2028-03-30T12:00:00Z", 1200)
        let entries = [zero, prior, future, earliest]
        let week = FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        XCTAssertTrue(week.entries.isEmpty)
        XCTAssertEqual(week.latestSessionDate, prior.startedAt)
        let year = FocusInsights(entries: entries, period: .year(prior.startedAt), now: now, calendar: calendar)
        XCTAssertEqual(year.entries.map(\.id), [prior.id])
        XCTAssertEqual(year.seconds, 1020)
        XCTAssertNil(FocusInsights(entries: [zero, future], period: .all, now: now, calendar: calendar).latestSessionDate)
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

    func testOffsetChangeAtQuarterToTheHourKeepsBothClockHours() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Chatham"))
        // In Chatham the clock moves between 02:45 and 03:45.
        for (start, expected) in [("2026-09-26T13:45:00Z", [2: 900, 3: 900, 4: 900]),
                                  ("2026-04-04T13:45:00Z", [2: 900, 3: 1800])] {
            var saved = entry("a", start, 2700)
            saved.runs = [FocusRun(start: saved.startedAt, end: saved.endedAt)]
            let report = FocusInsights(entries: [saved], period: .week, now: saved.endedAt, calendar: local)
            XCTAssertEqual(report.hourly.reduce(0, +), saved.seconds)
            for (hour, seconds) in expected { XCTAssertEqual(report.hourly[hour], seconds) }
        }
    }

    func testWeeklyChartAndAnnualCalendarSurviveAClockChangeAtMidnight() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        let dates = ["2026-09-04T15:00:00Z", "2026-09-05T15:00:00Z", "2026-09-06T15:00:00Z",
                     "2026-09-07T15:00:00Z", "2026-09-08T15:00:00Z", "2026-09-09T15:00:00Z"]
        let sessions = dates.enumerated().map { i, date in entry("s\(i)", date, 1800) }
        let now = at("2026-09-09T18:00:00Z")
        let week = FocusInsights(entries: sessions, period: .week, now: now, calendar: local)
        XCTAssertEqual(week.buckets.count, 7)
        XCTAssertEqual(week.buckets.map(\.seconds), [0, 1800, 1800, 1800, 1800, 1800, 1800])
        for bucket in week.buckets {
            XCTAssertEqual(week.sessions(in: bucket, calendar: local).count, bucket.sessionCount)
        }
        let year = FocusInsights(entries: sessions, period: .year(now), now: now, calendar: local)
        XCTAssertEqual(year.yearCalendar?.secondsByDay.reduce(0, +), year.seconds)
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
        let report = FocusInsights(entries: entries, period: .year(now), now: now, calendar: calendar)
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

    func testChartDrillDownUsesTheChosenPeriodAndExcludesTheNextBoundary() throws {
        let now = at("2026-03-12T21:00:00Z")
        let old = entry("old", "2026-03-05T14:00:00Z", 300)
        let first = entry("first", "2026-03-06T05:00:00Z", 600)
        let later = entry("later", "2026-03-07T04:59:59Z", 120)
        let next = entry("next", "2026-03-07T05:00:00Z", 900)
        let report = FocusInsights(entries: [old, next, first, later], period: .week, now: now, calendar: calendar)
        let day = try XCTUnwrap(report.buckets.first)
        XCTAssertEqual(day.sessionCount, 2)
        XCTAssertEqual(report.sessions(in: day, calendar: calendar).map(\.id), ["later", "first"])
        XCTAssertEqual(report.sessions(in: day, calendar: calendar).reduce(0) { $0 + $1.seconds }, day.seconds)
        let month = FocusInsights(entries: [old, next, first, later], period: .year(now), now: now, calendar: calendar)
        let march = try XCTUnwrap(month.buckets.last)
        XCTAssertEqual(month.sessions(in: march, calendar: calendar).count, march.sessionCount)
        XCTAssertEqual(march.sessionCount, 4)
    }

    func testYearToDateComparesThroughTheSameLocalDateAcrossLeapYears() throws {
        for (now, year, expectedEnd) in [
            ("2024-02-28T23:30:00Z", 2024, "2023-03-01T05:00:00Z"),
            ("2024-02-29T23:30:00Z", 2024, "2023-03-01T05:00:00Z"),
            ("2025-02-28T23:30:00Z", 2025, "2024-02-29T05:00:00Z"),
            ("2025-03-01T23:30:00Z", 2025, "2024-03-02T05:00:00Z"),
            ("2025-03-01T23:30:00Z", 2024, "2024-01-01T05:00:00Z"),
            ("2025-03-01T23:30:00Z", 2026, "2025-01-01T05:00:00Z")
        ] {
            let bounds = InsightPeriod.year(at("\(year)-07-01T12:00:00Z")).bounds(ending: at(now), first: nil, calendar: calendar)
            XCTAssertEqual(try XCTUnwrap(bounds.previous).end, at(expectedEnd), "\(year) viewed on \(now)")
        }
    }

    func testJapaneseCalendarKeepsYearsFromDifferentErasDistinct() throws {
        var local = Calendar(identifier: .japanese)
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        local.locale = Locale(identifier: "ja_JP")
        let old = entry("heisei", "1994-07-01T12:00:00Z", 600)
        let new = entry("reiwa", "2024-07-01T12:00:00Z", 1200)
        let now = at("2025-07-01T12:00:00Z")
        XCTAssertEqual(local.component(.year, from: old.startedAt), local.component(.year, from: new.startedAt))
        for saved in [old, new] {
            let report = FocusInsights(entries: [old, new], period: .year(saved.startedAt), now: now, calendar: local)
            XCTAssertEqual(report.entries.map(\.id), [saved.id])
            XCTAssertEqual(report.seconds, saved.seconds)
            XCTAssertEqual(report.availableYears, [now, new.startedAt, old.startedAt].map { local.dateInterval(of: .year, for: $0)!.start })
        }
        XCTAssertNotEqual(InsightPeriod.yearTitle(containing: old.startedAt, calendar: local),
                          InsightPeriod.yearTitle(containing: new.startedAt, calendar: local))
    }

    func testPausedHourStaysEmptyAfterRelaunchAndSavingLater() throws {
        let begin = at("2026-03-10T13:55:00Z") // 9:55 in New York.
        func after(_ minutes: Int) -> Date { begin.addingTimeInterval(Double(minutes * 60)) }
        var journal = Journal()
        journal.addTask(title: "Writing — Chapter", minutes: 25, steps: [], startImmediately: true, now: begin)
        journal.pauseOrResume(at: after(5))
        journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        journal.pauseOrResume(at: after(70))
        journal.pauseOrResume(at: after(80))
        journal.finish(at: after(180))
        journal.save(sessionID: try XCTUnwrap(journal.active?.id), note: "", markDone: false, at: after(190))
        let saved = try XCTUnwrap(journal.sessions.first)
        XCTAssertEqual(saved.verifiedRuns, [FocusRun(start: begin, end: after(5)), FocusRun(start: after(70), end: after(80))])
        let report = FocusInsights(entries: [saved], period: .week, now: after(190), calendar: calendar)
        XCTAssertEqual(report.estimatedSessions, 0)
        XCTAssertEqual(Array(report.hourly[9...11]), [300, 0, 600])
        XCTAssertEqual(report.hourly.reduce(0, +), 900)
    }

    func testHourDrillDownReconcilesToEveryCellAndCombinesRunsOfOneSession() {
        let start = at("2026-03-02T13:45:00Z")
        var split = entry("split", "2026-03-02T13:45:00Z", 3900, wall: 86400 + 2700)
        split.runs = [FocusRun(start: start, end: start.addingTimeInterval(2100)),
                      FocusRun(start: start.addingTimeInterval(86400 + 900), end: split.endedAt)]
        let other = entry("other", "2026-03-03T14:10:00Z", 600)
        let report = FocusInsights(entries: [split, other], period: .week, now: at("2026-03-04T16:00:00Z"), calendar: calendar)
        let credits = report.contributions(duringHour: 9, weekday: nil)
        XCTAssertEqual(credits.map(\.id), ["other", "split"])
        XCTAssertEqual(credits.map(\.seconds), [600, 3000])
        for hour in 0..<24 {
            XCTAssertEqual(report.contributions(duringHour: hour, weekday: nil).map(\.seconds).reduce(0, +), report.hourly[hour])
            for day in 0..<7 {
                XCTAssertEqual(report.contributions(duringHour: hour, weekday: day).map(\.seconds).reduce(0, +),
                               report.hoursByWeekday[day][hour])
            }
        }
        XCTAssertEqual(report.contributions(duringHour: 9, weekday: 1).map(\.seconds), [1200])
        XCTAssertEqual(report.contributions(duringHour: 9, weekday: 2).map(\.seconds), [600, 1800])
    }

    func testTimeOnReviewBeforeAnExtensionIsExcludedEvenWithTheHostClosed() throws {
        let start = at("2026-03-10T13:55:00Z")
        var journal = Journal()
        journal.addTask(title: "Read", minutes: 5, steps: [], startImmediately: true, now: start)
        let extra = start.addingTimeInterval(75 * 60)
        journal.active?.extendFiveMinutes(at: extra)
        journal = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        let later = extra.addingTimeInterval(90 * 60)
        journal.save(sessionID: try XCTUnwrap(journal.active?.id), note: "", markDone: false, at: later)
        let report = FocusInsights(entries: journal.sessions, period: .week, now: later, calendar: calendar)
        XCTAssertEqual(report.estimatedSessions, 0)
        XCTAssertEqual(Array(report.hourly[9...11]), [300, 0, 300])
        XCTAssertEqual(journal.sessions.first?.endedAt, extra.addingTimeInterval(300))
    }

    func testUnrecordedOrInconsistentIntervalsKeepTotalsAndShowEstimateCoverage() throws {
        let start = at("2026-11-01T05:55:00Z") // The first 1:55 on the fall clock change.
        var journal = Journal()
        journal.addTask(title: "Read", minutes: 30, steps: [], startImmediately: true, now: start)
        let firstEnd = start.addingTimeInterval(5 * 60)
        let secondStart = start.addingTimeInterval(55 * 60) // The second 1:50.
        journal.pauseOrResume(at: firstEnd)
        journal.pauseOrResume(at: secondStart)
        let end = secondStart.addingTimeInterval(20 * 60)
        let saved = try XCTUnwrap(journal.active).entry(at: end, note: "")
        let exact = FocusInsights(entries: [saved], period: .week, now: end, calendar: calendar)
        XCTAssertEqual(exact.hourly[1], 900)
        XCTAssertEqual(exact.hourly[2], 600)
        var invalid = saved
        invalid.id = "incorrect-run"
        invalid.runs = [FocusRun(start: end, end: start)]
        XCTAssertNil(invalid.verifiedRuns)
        var legacy = saved
        legacy.id = "legacy"
        legacy.runs = nil
        let mixed = FocusInsights(entries: [saved, invalid, legacy], period: .week, now: end, calendar: calendar)
        XCTAssertEqual(mixed.estimatedSessions, 2)
        XCTAssertEqual(mixed.hourly.reduce(0, +), 4500)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(journal.active)) as? [String: Any])
        object.removeValue(forKey: "recording")
        var oldActive = try JSONDecoder().decode(ActiveFocus.self, from: JSONSerialization.data(withJSONObject: object))
        oldActive.finish(at: end)
        let older = oldActive.entry(at: end, note: "")
        XCTAssertNil(older.runs)
        XCTAssertEqual(older.seconds, saved.seconds)
    }

    func testContinuousTimerMeasuresUseOnlyKnownIntervalsAndEligibleSessions() throws {
        let start = at("2026-03-10T13:00:00Z")
        func saved(_ id: String, index: Int, seconds: Int, split: Bool = false) -> FocusEntry {
            let date = start.addingTimeInterval(Double(index * 3600))
            let end = date.addingTimeInterval(Double(seconds + (split ? 600 : 0)))
            let runs = split
                ? [FocusRun(start: date, end: date.addingTimeInterval(300)), FocusRun(start: date.addingTimeInterval(900), end: end)]
                : [FocusRun(start: date, end: end)]
            return FocusEntry(id: id, taskID: nil, title: id, startedAt: date, endedAt: end, seconds: seconds, runs: runs)
        }
        let entries = [saved("first", index: 0, seconds: 300), saved("second", index: 1, seconds: 300),
                       saved("third", index: 2, seconds: 600), saved("fourth", index: 3, seconds: 900, split: true),
                       saved("fifth", index: 4, seconds: 1800, split: true), saved("short", index: 5, seconds: 299),
                       entry("legacy", "2026-03-10T19:00:00Z", 3600)]
        let now = at("2026-03-10T22:00:00Z")
        let report = FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        let summary = try XCTUnwrap(report.timerStretches)
        XCTAssertEqual(summary.sessions, 5)
        XCTAssertEqual(summary.singleStretch, 3)
        XCTAssertEqual(summary.longestSeconds, 1500)
        XCTAssertEqual(summary.longestSessionID, "fifth")
        let fewer = FocusInsights(entries: Array(entries.dropFirst()), period: .week, now: now, calendar: calendar)
        XCTAssertNil(fewer.timerStretches)
    }

    func testDisplayedTimerStretchesTotalExactlyAndJoinAdjacentRuns() throws {
        let start = at("2026-03-10T13:00:00Z")
        func run(_ from: Double, _ to: Double) -> FocusRun {
            FocusRun(start: start.addingTimeInterval(from), end: start.addingTimeInterval(to))
        }
        let entry = FocusEntry(id: "a", taskID: nil, title: "Write", startedAt: start, endedAt: start.addingTimeInterval(90),
                               seconds: 61, runs: [run(0, 10), run(10, 30.6), run(50, 80.6)])
        let stretches = try XCTUnwrap(entry.recordedStretches)
        XCTAssertEqual(stretches.map(\.seconds), [31, 30])
        XCTAssertEqual(stretches.map(\.interval), [run(0, 30.6), run(50, 80.6)])
        XCTAssertEqual(stretches.map(\.seconds).reduce(0, +), entry.seconds)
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
        XCTAssertEqual(FocusEntry.subject(in: "\u{FEFF}Văn học\u{00A0}—\u{00A0}Bản thảo"), "Văn học")
        XCTAssertNil(FocusEntry.subject(in: "Research\u{0085}—\u{0085}Notes"))
        XCTAssertEqual(FocusEntry.subject(in: "研究\u{200B} — 資料"), "研究\u{200B}")
        XCTAssertEqual(FocusEntry.subject(in: "Writing — \u{0301}First"), "Writing")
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
                                     calendar: calendar, formatDuration: { "\($0)s" })
        XCTAssertEqual(report.fileName, "Deep-2026-03-06-2026-03-12.png")
        XCTAssertEqual(report.totals, [0, 0, 0, 0, 1500, 0, 0])
        XCTAssertEqual(report.seconds, report.totals.reduce(0, +))
        XCTAssertEqual(report.sessions, 1)
        XCTAssertEqual(report.activeDays, 1)
        XCTAssertEqual(report.dayCount, 7)
        XCTAssertTrue(report.summary.contains("Ran to target · 1 of 1"))
        XCTAssertFalse(report.summary.localizedCaseInsensitiveContains("private"))
    }

    func testYearCardUsesLocalLeapDaysAndKeepsFutureDatesOutOfTheGrid() throws {
        var local = calendar
        local.firstWeekday = 2
        let dates = ["2024-01-01T16:00:00Z", "2024-01-03T16:00:00Z", "2024-01-04T16:00:00Z",
                     "2024-02-28T16:00:00Z", "2024-03-01T04:30:00Z"]
        let entries = dates.enumerated().map { index, date in entry("s\(index)", date, 600 * (index + 1)) }
        let now = at("2024-03-01T16:00:00Z")
        let insights = FocusInsights(entries: entries, period: .year(now), now: now, calendar: local)
        let year = try XCTUnwrap(insights.yearCalendar)
        XCTAssertEqual(year.firstRow, 0)
        XCTAssertEqual(year.columns, 53)
        XCTAssertEqual(year.months.count, 12)
        XCTAssertEqual(year.secondsByDay.count, 61)
        XCTAssertEqual(year.secondsByDay[59], 3000)
        XCTAssertEqual(year.secondsByDay.last, 0)
        XCTAssertEqual(year.secondsByDay.reduce(0, +), insights.seconds)
        let card = FocusShareReport(insights, calendar: local, formatDuration: String.init)
        XCTAssertEqual(card.monthLabels.count, 12)
        XCTAssertTrue(card.summary.contains("Most in a day · 3000"))
        XCTAssertNil(FocusInsights(entries: entries, period: .all, now: now, calendar: local).yearCalendar)
        XCTAssertNil(FocusInsights(entries: Array(entries.prefix(4)), period: .year(now), now: now, calendar: local).yearCalendar)
        let finished = FocusInsights(entries: entries, period: .year(now), now: at("2025-01-03T12:00:00Z"), calendar: local)
        XCTAssertEqual(finished.yearCalendar?.secondsByDay.count, 366)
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

    func testDesktopContextSurvivesReimportAndMissingOrMalformedOptionalFields() throws {
        func backup(_ details: String) -> Data {
            Data("""
            {"version":3,"dailyItems":[],"sessions":[{"id":"a","task":"Research","startedAt":1741615200000,"durationSeconds":600,\(details)}]}
            """.utf8)
        }
        var journal = Journal()
        XCTAssertEqual(try journal.importDesktop(backup(#""mood":11,"interruptions":"unknown""#)).message, "Added 1 focus session.")
        XCTAssertNil(journal.sessions[0].desktopContext)
        _ = try journal.importDesktop(backup(#""mood":7,"interruptions":-1"#))
        journal.updateSessionNote(id: "a", note: "My revised pickup")
        XCTAssertEqual(journal.sessions[0].desktopContext, DesktopSessionContext(mood: 7, interruptions: nil))
        let enriched = try journal.importDesktop(backup(#""mood":4,"interruptions":0"#))
        XCTAssertEqual(enriched.sessions, 0)
        XCTAssertEqual(enriched.updatedSessions, 1)
        XCTAssertEqual(enriched.message, "Updated desktop details for 1 saved session.")
        XCTAssertEqual(try journal.importDesktop(backup(#""mood":4,"interruptions":0"#)).message, "Your journal is up to date with this backup.")
        let restored = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
        XCTAssertEqual(restored.sessions[0].desktopContext, DesktopSessionContext(mood: 7, interruptions: 0))
        XCTAssertEqual(restored.sessions[0].note, "My revised pickup")
    }

    func testDesktopPatternsUseOnlyRecordedRatingsAndEligibleInterruptionCounts() throws {
        let now = at("2026-03-12T21:00:00Z")
        var entries = (1...5).map { i in
            var saved = entry("desk-\(i)", "2026-03-11T12:00:00Z", 600)
            saved.desktopContext = DesktopSessionContext(mood: i + 2, interruptions: i - 1)
            return saved
        }
        var short = entry("short", "2026-03-11T13:00:00Z", 60)
        short.desktopContext = DesktopSessionContext(mood: 8, interruptions: 10)
        entries += [short, entry("legacy", "2026-03-11T15:00:00Z", 1800)]
        let report = FocusInsights(entries: entries, period: .week, now: now, calendar: calendar)
        let patterns = try XCTUnwrap(report.desktopPatterns)
        XCTAssertEqual(patterns.ratedSessions, 6)
        XCTAssertEqual(patterns.meanMood, 5.5)
        XCTAssertEqual(patterns.countedSessions, 5)
        XCTAssertEqual(patterns.interruptionsPerHour, 12)
        XCTAssertEqual(patterns.entries.count, 6)
        XCTAssertNil(FocusInsights(entries: Array(entries.prefix(4)), period: .week, now: now, calendar: calendar).desktopPatterns)
        let share = FocusShareReport(report, calendar: calendar, formatDuration: String.init)
        XCTAssertFalse(share.summary.localizedCaseInsensitiveContains("mood"))
        XCTAssertFalse(share.summary.localizedCaseInsensitiveContains("interruption"))
    }

    func testOverlappingBackupsCountEachChangedSessionOnlyOnce() throws {
        let base = #"{"id":"page","task":"Revision","startedAt":1000,"durationSeconds":300"#
        func backup(_ fields: String) -> Data {
            Data((#"{"version":3,"dailyItems":[],"sessions":["# + base + fields + "}]}").utf8)
        }
        var journal = Journal()
        let added = try journal.importDesktop(backup(""))
        let mood = try journal.importDesktop(backup(#","mood":8"#))
        let interruptions = try journal.importDesktop(backup(#","interruptions":2"#))

        var updating = DesktopImportResult()
        updating.include(mood)
        updating.include(interruptions)
        XCTAssertEqual(updating.message, "Updated desktop details for 1 saved session.")

        var restoring = added
        restoring.include(updating)
        XCTAssertEqual(restoring.message, "Added 1 focus session.")
        XCTAssertEqual(journal.sessions.first?.desktopContext, DesktopSessionContext(mood: 8, interruptions: 2))
    }

    func testPreparingAnImportKeepsTheSourceAndEncodesOnlyAnActualChange() throws {
        let data = Data(#"{"version":3,"dailyItems":[],"sessions":[{"id":"desktop","task":"Research","startedAt":1741615200000,"durationSeconds":600,"mood":7}]}"#.utf8)
        let original = Journal()
        let prepared = try original.preparingDesktopImport(data)
        XCTAssertTrue(original.sessions.isEmpty)
        XCTAssertEqual(prepared.result.sessions, 1)
        let encoded = try XCTUnwrap(prepared.encoded)
        XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: encoded), prepared.journal)
        XCTAssertNil(try prepared.journal.preparingDesktopImport(data).encoded)
    }
}
