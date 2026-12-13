import Foundation

enum InsightPeriod: Hashable {
    case week, month, quarter, year(Date), all

    func bounds(ending now: Date, first: Date?, calendar: Calendar) -> (start: Date, end: Date, previous: DateInterval?) {
        let today = calendar.startOfDay(for: now)
        let end = calendar.dateInterval(of: .day, for: now)!.end
        switch self {
        case .week, .month, .quarter:
            let days = self == .week ? 7 : (self == .month ? 30 : 90)
            let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -days, to: end)!)
            let prior = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -days, to: start)!)
            return (start, end, DateInterval(start: prior, end: start))
        case let .year(date):
            let year = calendar.dateInterval(of: .year, for: date)!
            let start = year.start
            let prior = calendar.dateInterval(of: .year, for: start.addingTimeInterval(-1))!.start
            guard today >= start else { return (start, start, DateInterval(start: prior, duration: 0)) }
            guard end < year.end else { return (start, year.end, DateInterval(start: prior, end: start)) }
            // Map the last included date. Shifting the exclusive end loses or gains a day near leap day.
            let priorDay = calendar.date(byAdding: .year, value: -1, to: today)!
            return (start, end, DateInterval(start: prior, end: calendar.dateInterval(of: .day, for: priorDay)!.end))
        case .all:
            return (calendar.startOfDay(for: min(first ?? today, today)), end, nil)
        }
    }

    static func yearTitle(containing date: Date, calendar: Calendar) -> String {
        let year = calendar.dateInterval(of: .year, for: date)!
        let formatter = DateFormatter()
        formatter.locale = calendar.locale ?? .current
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        switch calendar.identifier {
        case .japanese: formatter.setLocalizedDateFormatFromTemplate("Gy")
        case .chinese: formatter.setLocalizedDateFormatFromTemplate("rU")
        default: formatter.setLocalizedDateFormatFromTemplate("y")
        }
        let first = formatter.string(from: year.start)
        let last = formatter.string(from: year.end.addingTimeInterval(-1))
        return first == last ? first : "\(first) – \(last)"
    }
}

struct FocusInsights {
    struct Bucket: Identifiable {
        let date: Date
        let seconds: Int
        let sessionCount: Int
        var id: Date { date }
    }

    struct Group: Identifiable {
        enum TaskContext: Equatable {
            case subject(String)
            case lastSession(Date)
        }

        let id: String
        let name: String
        let entries: [FocusEntry]
        let seconds: Int
        var taskContext: TaskContext?
    }

    struct HourContribution: Identifiable {
        let entry: FocusEntry
        let seconds: Int
        var id: String { entry.id }
    }

    struct StretchSummary {
        var sessions = 0
        var singleStretch = 0
        var longestSeconds = 0
        var longestSessionID: String?

        mutating func include(_ stretches: [FocusStretch], entry: FocusEntry) {
            guard entry.seconds >= 300, let longest = stretches.lazy.map(\.seconds).max() else { return }
            sessions += 1
            if stretches.count == 1 { singleStretch += 1 }
            if longest > longestSeconds {
                longestSeconds = longest
                longestSessionID = entry.id
            }
        }
    }

    struct DesktopPatterns {
        let entries: [FocusEntry]
        let ratedSessions: Int
        let meanMood: Double?
        let quality: FocusQuality?
        var countedSessions: Int { quality?.current.samples.count ?? entries.filter { $0.seconds >= 300 && $0.desktopContext?.interruptions != nil }.count }
        var interruptionsPerHour: Double? { quality?.current.rate }

        init?(_ selected: [FocusEntry], previous: [FocusEntry], calendar: Calendar) {
            let recorded = selected.filter { $0.desktopContext != nil }
            let moods = recorded.compactMap { $0.desktopContext?.mood }
            quality = FocusQuality(source: .desktop, selected: recorded, previous: previous, calendar: calendar)
            guard moods.count >= 5 || quality != nil else { return nil }
            entries = recorded
            ratedSessions = moods.count
            meanMood = moods.count >= 5 ? Double(moods.reduce(0, +)) / Double(moods.count) : nil
        }
    }

    private struct IntervalCredit {
        let entryIndex: Int
        var seconds: Int
    }

    private let creditsByWeekdayHour: [[IntervalCredit]]
    struct YearCalendar {
        struct Month {
            let column: Int
            let date: Date
        }

        let firstRow: Int
        let columns: Int
        let months: [Month]
        let secondsByDay: [Int]

        init?(start: Date, end: Date, entriesByDay: [Date: [FocusEntry]], calendar: Calendar) {
            guard let year = calendar.dateInterval(of: .year, for: start),
                  let dayCount = calendar.dateComponents([.day], from: start, to: year.end).day,
                  dayCount > 0 else { return nil }
            let offset = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
            firstRow = offset
            columns = (offset + dayCount + 6) / 7

            var months: [Month] = []
            var days: [Int] = []
            var date = start
            for index in 0..<dayCount {
                if calendar.component(.day, from: date) == 1 {
                    months.append(Month(column: (offset + index) / 7, date: date))
                }
                if date < end {
                    days.append(entriesByDay[date]?.reduce(0) { $0 + $1.seconds } ?? 0)
                }
                guard let next = calendar.dateInterval(of: .day, for: date)?.end, next > date else { break }
                date = next
            }
            self.months = months
            secondsByDay = days
        }
    }

    let yearCalendar: YearCalendar?
    let availableYears: [Date]
    let latestSessionDate: Date?
    let firstDay: Date
    let lastDay: Date
    let entries: [FocusEntry]
    let seconds: Int
    let activeDays: Int
    let dayCount: Int
    let previousSeconds: Int?
    let reachedTarget: Int
    let knownTargets: Int
    let bucketUnit: Calendar.Component
    let buckets: [Bucket]
    let estimatedSessions: Int
    let timerStretches: StretchSummary?
    let timerSessionCount: Int
    let trackedEntries: [FocusEntry]
    let offTaskMinutes: Int
    let desktopPatterns: DesktopPatterns?
    let phoneQuality: FocusQuality?
    let moodTrend: MoodTrend?
    let rhythm: FocusRhythm
    let previousWeek: [Int]?
    let taskPace: TaskPace?
    let hourly: [Int]
    let hoursByWeekday: [[Int]]
    let typicalStart: Int?
    let typicalEnd: Int?
    let weekdayAverages: [Int]
    let tasks: [Group]
    let subjects: [Group]

    var peakHour: Int? {
        guard entries.count >= 5, activeDays >= 3, let maximum = hourly.max(),
              let peak = hourly.firstIndex(of: maximum), hourly.lastIndex(of: maximum) == peak else { return nil }
        return peak
    }

    var bestWeekday: Int? {
        guard entries.count >= 5, activeDays >= 3, let maximum = weekdayAverages.max(),
              let day = weekdayAverages.firstIndex(of: maximum), weekdayAverages.lastIndex(of: maximum) == day else { return nil }
        return day
    }

    /// Move through the repeating week in clock order, skipping empty hours.
    func adjacentFocusHour(weekday: Int, hour: Int, forward: Bool) -> (weekday: Int, hour: Int)? {
        let count = 7 * 24
        let start = weekday * 24 + hour
        for distance in 1..<count {
            let cell = (start + (forward ? distance : -distance) + count) % count
            if hoursByWeekday[cell / 24][cell % 24] > 0 { return (cell / 24, cell % 24) }
        }
        return nil
    }

    func peakCell(firstWeekday: Int) -> (weekday: Int, hour: Int) {
        var best = (weekday: firstWeekday - 1, hour: 0)
        for offset in 0..<7 {
            let day = (firstWeekday - 1 + offset) % 7
            for hour in 0..<24 where hoursByWeekday[day][hour] > hoursByWeekday[best.weekday][best.hour] {
                best = (day, hour)
            }
        }
        return best
    }

    var averageBlock: Int { entries.isEmpty ? 0 : Int((Double(seconds) / Double(entries.count)).rounded()) }
    var perActiveDay: Int { activeDays == 0 ? 0 : Int((Double(seconds) / Double(activeDays)).rounded()) }
    var longest: Int { entries.map(\.seconds).max() ?? 0 }

    init(entries source: [FocusEntry], tasks plannedTasks: [FocusTask] = [], period: InsightPeriod, now: Date, calendar: Calendar) {
        // The desktop dashboard and History assign a saved block to its local start day.
        let valid = source.filter { $0.seconds > 0 && $0.startedAt <= now }
        let recordedDates = valid.map(\.startedAt)
        latestSessionDate = recordedDates.max()
        var year = calendar.dateInterval(of: .year, for: now)!
        var years = Set([year.start])
        for entry in valid where entry.startedAt < year.start || entry.startedAt >= year.end {
            guard let interval = calendar.dateInterval(of: .year, for: entry.startedAt) else { continue }
            year = interval
            years.insert(year.start)
        }
        availableYears = years.sorted(by: >)
        let bounds = period.bounds(ending: now, first: recordedDates.min(), calendar: calendar)
        firstDay = bounds.start
        lastDay = max(bounds.start, calendar.startOfDay(for: bounds.end.addingTimeInterval(-1)))
        taskPace = bounds.start < bounds.end
            ? TaskPace(tasks: plannedTasks, recorded: valid, firstDay: period == .all ? nil : firstDay,
                       lastDay: lastDay, zone: calendar.timeZone) : nil
        let selected = valid.filter { $0.startedAt >= bounds.start && $0.startedAt < bounds.end }
            .sorted { $0.startedAt > $1.startedAt }
        entries = selected
        trackedEntries = selected.filter { $0.offTaskMinutes != nil }
        offTaskMinutes = trackedEntries.reduce(0) { $0 + max(0, min($1.offTaskMinutes ?? 0, $1.seconds / 60)) }
        let prior = bounds.previous.map { prior in
            valid.filter { $0.startedAt >= prior.start && $0.startedAt < prior.end }
        }
        desktopPatterns = DesktopPatterns(selected, previous: prior ?? [], calendar: calendar)
        phoneQuality = FocusQuality(source: .phone, selected: selected, previous: prior ?? [], calendar: calendar)
        moodTrend = MoodTrend(selected, calendar: calendar)
        rhythm = FocusRhythm(entries: selected, calendar: calendar)
        if period == .week, let prior, let start = bounds.previous?.start, !prior.isEmpty {
            var days = Array(repeating: 0, count: 7)
            for entry in prior {
                if let day = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: entry.startedAt)).day,
                   days.indices.contains(day) { days[day] += entry.seconds }
            }
            previousWeek = days
        } else {
            previousWeek = nil
        }
        seconds = selected.reduce(0) { $0 + $1.seconds }
        previousSeconds = prior?.reduce(0) { $0 + $1.seconds }
        let byDay = Dictionary(grouping: selected) { calendar.startOfDay(for: $0.startedAt) }
        activeDays = byDay.count
        if case .year = period, byDay.count >= 5 {
            yearCalendar = YearCalendar(start: bounds.start, end: bounds.end, entriesByDay: byDay, calendar: calendar)
        } else {
            yearCalendar = nil
        }
        let count = calendar.dateComponents([.day], from: bounds.start, to: bounds.end).day ?? 0
        dayCount = count
        let targets = selected.compactMap { entry -> Bool? in
            guard let target = entry.targetSeconds, target > 0 else { return nil }
            return entry.seconds >= target - 30
        }
        knownTargets = targets.count
        reachedTarget = targets.filter { $0 }.count

        let unit: Calendar.Component
        switch period {
        case .week, .month: unit = .day
        case .quarter: unit = .weekOfYear
        case .year: unit = .month
        case .all: unit = count <= 31 ? .day : (count <= 730 ? .month : .year)
        }
        bucketUnit = unit
        let sums = byDay.reduce(into: [Date: (seconds: Int, sessions: Int)]()) { totals, pair in
            if let start = calendar.dateInterval(of: unit, for: pair.key)?.start {
                totals[start, default: (0, 0)].seconds += pair.value.reduce(0) { $0 + $1.seconds }
                totals[start, default: (0, 0)].sessions += pair.value.count
            }
        }
        var timeline: [Bucket] = []
        if var date = calendar.dateInterval(of: unit, for: bounds.start)?.start {
            // Keep pathological imported dates from expanding into millions of empty chart marks.
            if unit == .year && count > 366 * 120 {
                timeline = sums.sorted { $0.key < $1.key }.map { date, total in
                    Bucket(date: date, seconds: total.seconds, sessionCount: total.sessions)
                }
            } else {
                while date < bounds.end {
                    let sum = sums[date] ?? (seconds: 0, sessions: 0)
                    timeline.append(Bucket(date: date, seconds: sum.seconds, sessionCount: sum.sessions))
                    guard let next = calendar.dateInterval(of: unit, for: date)?.end, next > date else { break }
                    date = next
                }
            }
        }
        buckets = timeline

        var grid = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var hours = Array(repeating: 0, count: 24)
        var weekdays = Array(repeating: 0, count: 7)
        var estimated = 0
        var stretches = StretchSummary()
        var dayBounds: [Date: (first: Date, last: Date)] = [:]
        let measureDays = selected.count >= 5 && byDay.count >= 3
        var credits = Array(repeating: [IntervalCredit](), count: 7 * 24)
        for (entryIndex, entry) in selected.enumerated() {
            let runs: [FocusRun]
            if let recorded = entry.recordedStretches {
                runs = recorded.map(\.interval)
                stretches.include(recorded, entry: entry)
            } else {
                estimated += 1
                runs = [FocusRun(start: entry.startedAt, end: entry.startedAt.addingTimeInterval(Self.wallTime(entry)))]
            }
            if measureDays, let first = runs.first, let last = runs.last {
                let day = calendar.startOfDay(for: entry.startedAt)
                let bounds = dayBounds[day]
                dayBounds[day] = (min(bounds?.first ?? first.start, first.start), max(bounds?.last ?? last.end, last.end))
            }
            let duration = runs.reduce(0) { $0 + $1.duration }
            var elapsed: TimeInterval = 0
            var credited = 0
            for run in runs {
                var at = run.start
                var transition = calendar.timeZone.nextDaylightSavingTimeTransition(after: at)
                while at < run.end {
                    guard let hour = calendar.dateInterval(of: .hour, for: at), hour.end > at else { break }
                    // Some regions change their offset partway through a local clock hour.
                    let next = min(hour.end, transition ?? run.end, run.end)
                    if next == transition { transition = calendar.timeZone.nextDaylightSavingTimeTransition(after: next) }
                    let through = Int(((elapsed + next.timeIntervalSince(run.start)) / duration * Double(entry.seconds)).rounded())
                    let share = through - credited
                    let index = calendar.component(.hour, from: at)
                    let weekday = calendar.component(.weekday, from: at) - 1
                    hours[index] += share
                    weekdays[weekday] += share
                    grid[weekday][index] += share
                    if share > 0 {
                        let cell = weekday * 24 + index
                        if credits[cell].last?.entryIndex == entryIndex {
                            let last = credits[cell].count - 1
                            credits[cell][last].seconds += share
                        } else {
                            credits[cell].append(IntervalCredit(entryIndex: entryIndex, seconds: share))
                        }
                    }
                    credited = through
                    at = next
                }
                elapsed += run.duration
            }
        }
        creditsByWeekdayHour = credits
        estimatedSessions = estimated
        timerSessionCount = stretches.sessions
        timerStretches = stretches.sessions >= 5 ? stretches : nil
        func minute(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }
        typicalStart = Self.median(dayBounds.values.map { minute($0.first) })
        typicalEnd = Self.median(dayBounds.map { day, bounds in
            let offset = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: bounds.last)).day ?? 0
            return offset * 1440 + minute(bounds.last)
        })
        hourly = hours
        hoursByWeekday = grid
        let firstWeekday = calendar.component(.weekday, from: bounds.start) - 1
        weekdayAverages = weekdays.enumerated().map { index, value in
            let days = count / 7 + ((index - firstWeekday + 7) % 7 < count % 7 ? 1 : 0)
            return days > 0 ? Int((Double(value) / Double(days)).rounded()) : 0
        }

        // IDs keep same-named tasks distinct. Old unlinked blocks are grouped by their recorded title.
        tasks = Self.taskGroups(selected)
        let groupedSubjects = Self.groups(selected, key: { $0.insightSubject.map { "subject:" + SavedSubject.key($0) } ?? "none" },
                                          name: { $0.insightSubject.map(SavedSubject.clean) ?? "No subject" })
        subjects = groupedSubjects.contains { $0.id != "none" } ? groupedSubjects : []
    }

    func sessions(in bucket: Bucket, calendar: Calendar) -> [FocusEntry] {
        guard let end = calendar.dateInterval(of: bucketUnit, for: bucket.date)?.end else { return [] }
        return entries.filter { $0.startedAt >= bucket.date && $0.startedAt < end }
    }

    func contributions(duringHour hour: Int, weekday: Int?) -> [HourContribution] {
        guard (0..<24).contains(hour) else { return [] }
        let days = weekday.map { [$0] } ?? Array(0..<7)
        var totals: [Int: Int] = [:]
        for day in days where (0..<7).contains(day) {
            for credit in creditsByWeekdayHour[day * 24 + hour] {
                totals[credit.entryIndex, default: 0] += credit.seconds
            }
        }
        // The report's entries already run from newest to oldest.
        return totals.sorted { $0.key < $1.key }.map { HourContribution(entry: entries[$0.key], seconds: $0.value) }
    }

    private static func wallTime(_ entry: FocusEntry) -> TimeInterval {
        let span = entry.endedAt.timeIntervalSince(entry.startedAt)
        return span > 0 && span <= 86_400 ? span : Double(entry.seconds)
    }

    private static func median(_ values: [Int]) -> Int? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    private static func taskGroups(_ entries: [FocusEntry]) -> [Group] {
        let result = groups(entries, key: { $0.taskID.map { "id:" + $0 } ?? "name:" + $0.title.lowercased() },
                            name: { $0.title })
        return distinguishingSameNamedTasks(result)
    }

    static func distinguishingSameNamedTasks(_ groups: [Group]) -> [Group] {
        var result = groups
        let byTitle = Dictionary(grouping: result.indices, by: { result[$0].name.lowercased() })
        for indices in byTitle.values where indices.count > 1 {
            var subjects: [Int: String] = [:]
            for index in indices {
                let records = result[index].entries
                if let subject = records.first?.insightSubject,
                   records.dropFirst().allSatisfy({ $0.insightSubject?.caseInsensitiveCompare(subject) == .orderedSame }) {
                    subjects[index] = subject
                }
            }
            let bySubject = Dictionary(grouping: subjects.values, by: { $0.lowercased() })
            for index in indices {
                if let subject = subjects[index], bySubject[subject.lowercased()]?.count == 1 {
                    result[index].taskContext = .subject(subject)
                } else if let latest = result[index].entries.first {
                    result[index].taskContext = .lastSession(latest.startedAt)
                }
            }
        }
        return result
    }

    private static func groups(_ entries: [FocusEntry], key: (FocusEntry) -> String,
                               name: (FocusEntry) -> String) -> [Group] {
        Dictionary(grouping: entries, by: key).compactMap { id, group in
            guard let first = group.first else { return nil }
            return Group(id: id, name: name(first), entries: group, seconds: group.reduce(0) { $0 + $1.seconds })
        }.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            if $0.name != $1.name { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return $0.id < $1.id
        }
    }
}

/// A sparse breakdown of the same intervals used by the Insights timeline.
/// Session boundaries, date exclusions and subject identity all come from the report.
struct SubjectTimeline {
    struct Total: Equatable {
        var seconds = 0
        var sessions = 0
    }

    struct Segment: Identifiable {
        let id: String
        let name: String
        let start: Int
        let total: Total
    }

    struct Column: Identifiable {
        let id: Int
        let date: Date
        let segments: [Segment]
        let total: Total

        func value(for subject: String?) -> Total {
            guard let subject else { return total }
            return segments.first { $0.id == subject }?.total ?? Total()
        }
    }

    let report: FocusInsights
    let groups: [FocusInsights.Group]
    let columns: [Column]
    let canGoBack: Bool

    init(report: FocusInsights, calendar: Calendar, earliest: Date? = nil) {
        self.report = report
        canGoBack = earliest.map { $0 < report.firstDay } ?? false
        // A previous week can contain just untagged sessions. Keep them visible.
        let groups = report.subjects.isEmpty && !report.entries.isEmpty
            ? [FocusInsights.Group(id: "none", name: "No subject", entries: report.entries, seconds: report.seconds)]
            : report.subjects
        self.groups = groups
        var stacks: [Date: [Segment]] = [:]
        for group in groups {
            var values: [Date: Total] = [:]
            for entry in group.entries {
                guard let date = calendar.dateInterval(of: report.bucketUnit, for: entry.startedAt)?.start else { continue }
                values[date, default: Total()].seconds += entry.seconds
                values[date, default: Total()].sessions += 1
            }
            for (date, total) in values {
                let last = stacks[date]?.last
                let start = (last?.start ?? 0) + (last?.total.seconds ?? 0)
                stacks[date, default: []].append(Segment(id: group.id, name: group.name, start: start, total: total))
            }
        }
        columns = report.buckets.enumerated().map { index, bucket in
            Column(id: index, date: bucket.date, segments: stacks[bucket.date] ?? [],
                   total: Total(seconds: bucket.seconds, sessions: bucket.sessionCount))
        }
    }

    static func page(current: FocusInsights, history: [FocusEntry], weeksBack: Int, calendar: Calendar) -> Self {
        let earliest = history.lazy.filter { $0.seconds > 0 }.map(\.startedAt).min()
        guard weeksBack > 0,
              let end = calendar.date(byAdding: .day, value: 1 - 7 * weeksBack, to: current.lastDay) else {
            return Self(report: current, calendar: calendar, earliest: earliest)
        }
        let older = FocusInsights(entries: history, period: .week, now: end.addingTimeInterval(-0.001), calendar: calendar)
        return Self(report: older, calendar: calendar, earliest: earliest)
    }

    func value(subject: String?, column: Int?) -> Total {
        if let column, columns.indices.contains(column) { return columns[column].value(for: subject) }
        guard let subject else { return Total(seconds: report.seconds, sessions: report.entries.count) }
        guard let group = groups.first(where: { $0.id == subject }) else { return Total() }
        return Total(seconds: group.seconds, sessions: group.entries.count)
    }

    func sessions(in group: FocusInsights.Group, column: Int?, calendar: Calendar) -> [FocusEntry] {
        guard let column, columns.indices.contains(column),
              let interval = calendar.dateInterval(of: report.bucketUnit, for: columns[column].date) else { return group.entries }
        return group.entries.filter { $0.startedAt >= interval.start && $0.startedAt < interval.end }
    }
}

// Only aggregate values reach the renderer or either share representation.
struct FocusShareReport: Identifiable {
    let id = UUID()
    let dateRange: String
    let fileName: String
    let firstLabel: String
    let lastLabel: String
    let yearCalendar: FocusInsights.YearCalendar?
    let monthLabels: [String]
    let chartTitle: String
    let totals: [Int]
    let seconds: Int
    let sessions: Int
    let activeDays: Int
    let dayCount: Int
    let longest: Int
    let summary: String

    init(_ report: FocusInsights, calendar: Calendar, formatDuration: (Int) -> String) {
        yearCalendar = report.yearCalendar
        let dates = DateFormatter()
        dates.locale = calendar.locale ?? .current
        dates.calendar = calendar
        dates.timeZone = calendar.timeZone
        dates.setLocalizedDateFormatFromTemplate("MMM")
        monthLabels = report.yearCalendar?.months.map { dates.string(from: $0.date) } ?? []
        dates.setLocalizedDateFormatFromTemplate("yMMMd")
        let start = dates.string(from: report.firstDay)
        let end = dates.string(from: report.lastDay)
        dateRange = start == end ? start : "\(start) – \(end)"
        let firstKey = Journal.dayKey(report.firstDay, zone: calendar.timeZone)
        let lastKey = Journal.dayKey(report.lastDay, zone: calendar.timeZone)
        fileName = "Deep-\(firstKey)-\(lastKey).png"

        switch report.bucketUnit {
        case .year: dates.setLocalizedDateFormatFromTemplate("y")
        case .month: dates.setLocalizedDateFormatFromTemplate("yMMM")
        default: dates.setLocalizedDateFormatFromTemplate("MMMd")
        }
        firstLabel = dates.string(from: report.firstDay)
        lastLabel = dates.string(from: report.lastDay)
        // Keep even unusually long imported histories legible at the export width.
        let stride = max(1, (report.buckets.count + 39) / 40)
        totals = Swift.stride(from: 0, to: report.buckets.count, by: stride).map { start in
            report.buckets[start..<min(start + stride, report.buckets.count)].reduce(0) { $0 + $1.seconds }
        }
        switch (stride, report.bucketUnit) {
        case (1, .day): chartTitle = "Focus by day"
        case (1, .weekOfYear): chartTitle = "Focus by week"
        case (1, .month): chartTitle = "Focus by month"
        case (1, .year): chartTitle = "Focus by year"
        default: chartTitle = "Focus over time"
        }
        seconds = report.seconds
        sessions = report.entries.count
        activeDays = report.activeDays
        dayCount = report.dayCount
        longest = report.longest
        let numbers = NumberFormatter()
        numbers.locale = dates.locale
        numbers.numberStyle = .decimal
        func count(_ value: Int) -> String { numbers.string(from: NSNumber(value: value)) ?? String(value) }
        var lines = [
            "Deep · \(dateRange)",
            "Focus time · \(formatDuration(seconds))",
            "Sessions · \(count(sessions))",
            "Active days · \(count(activeDays)) of \(count(dayCount))",
            "Average session · \(formatDuration(report.averageBlock))",
            "Longest session · \(formatDuration(longest))",
            "Per active day · \(formatDuration(report.perActiveDay))"
        ]
        if report.knownTargets > 0 {
            lines.append("Ran to target · \(count(report.reachedTarget)) of \(count(report.knownTargets))")
        }
        if let peak = report.yearCalendar?.secondsByDay.max() {
            lines.append("Most in a day · \(formatDuration(peak))")
        }
        summary = lines.joined(separator: "\n")
    }
}
