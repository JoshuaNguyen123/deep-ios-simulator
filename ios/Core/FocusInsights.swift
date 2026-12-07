import Foundation

enum InsightPeriod: Hashable {
    case week, month, quarter, year(Int), all

    func bounds(ending now: Date, first: Date?, calendar: Calendar) -> (start: Date, end: Date, previous: DateInterval?) {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today)!
        switch self {
        case .week, .month, .quarter:
            let days = self == .week ? 7 : (self == .month ? 30 : 90)
            let start = calendar.date(byAdding: .day, value: -days, to: end)!
            let prior = calendar.date(byAdding: .day, value: -days, to: start)!
            return (start, end, DateInterval(start: prior, end: start))
        case let .year(year):
            let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
            let stop = min(end, calendar.date(byAdding: .year, value: 1, to: start)!)
            let prior = calendar.date(byAdding: .year, value: -1, to: start)!
            let priorEnd = calendar.date(byAdding: .year, value: -1, to: max(start, stop))!
            return (start, max(start, stop), DateInterval(start: prior, end: priorEnd))
        case .all:
            return (calendar.startOfDay(for: min(first ?? today, today)), end, nil)
        }
    }
}

struct FocusInsights {
    struct Bucket: Identifiable {
        let date: Date
        let seconds: Int
        var id: Date { date }
    }

    struct Group: Identifiable {
        let id: String
        let name: String
        let entries: [FocusEntry]
        let seconds: Int
    }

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

    var averageBlock: Int { entries.isEmpty ? 0 : Int((Double(seconds) / Double(entries.count)).rounded()) }
    var perActiveDay: Int { activeDays == 0 ? 0 : Int((Double(seconds) / Double(activeDays)).rounded()) }
    var longest: Int { entries.map(\.seconds).max() ?? 0 }

    init(entries source: [FocusEntry], period: InsightPeriod, now: Date, calendar: Calendar) {
        // The desktop dashboard and History assign a saved block to its local start day.
        let valid = source.filter { $0.seconds > 0 && $0.startedAt <= now }
        let bounds = period.bounds(ending: now, first: valid.map(\.startedAt).min(), calendar: calendar)
        firstDay = bounds.start
        lastDay = calendar.date(byAdding: .day, value: -1, to: bounds.end) ?? bounds.start
        let selected = valid.filter { $0.startedAt >= bounds.start && $0.startedAt < bounds.end }
            .sorted { $0.startedAt > $1.startedAt }
        entries = selected
        seconds = selected.reduce(0) { $0 + $1.seconds }
        previousSeconds = bounds.previous.map { prior in
            valid.reduce(0) { $0 + ($1.startedAt >= prior.start && $1.startedAt < prior.end ? $1.seconds : 0) }
        }
        let byDay = Dictionary(grouping: selected) { calendar.startOfDay(for: $0.startedAt) }
        activeDays = byDay.count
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
        let sums = byDay.reduce(into: [Date: Int]()) { totals, pair in
            if let start = calendar.dateInterval(of: unit, for: pair.key)?.start {
                totals[start, default: 0] += pair.value.reduce(0) { $0 + $1.seconds }
            }
        }
        var timeline: [Bucket] = []
        if var date = calendar.dateInterval(of: unit, for: bounds.start)?.start {
            // Keep pathological imported dates from expanding into millions of empty chart marks.
            if unit == .year && count > 366 * 120 {
                timeline = sums.keys.sorted().map { Bucket(date: $0, seconds: sums[$0] ?? 0) }
            } else {
                while date < bounds.end {
                    timeline.append(Bucket(date: date, seconds: sums[date] ?? 0))
                    guard let next = calendar.date(byAdding: unit, value: 1, to: date), next > date else { break }
                    date = next
                }
            }
        }
        buckets = timeline

        var firstMinutes: [Int] = []
        var lastMinutes: [Int] = []
        var grid = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        if selected.count >= 5 && byDay.count >= 3 {
            func minute(_ date: Date) -> Int {
                calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            }
            for blocks in byDay.values {
                if let first = blocks.map(\.startedAt).min(), let dayStart = calendar.dateInterval(of: .day, for: first)?.start {
                    firstMinutes.append(minute(first))
                    let last = blocks.map { $0.startedAt.addingTimeInterval(Self.wallTime($0)) }.max() ?? first
                    let daysLater = calendar.dateComponents([.day], from: dayStart, to: calendar.startOfDay(for: last)).day ?? 0
                    lastMinutes.append(daysLater * 1440 + minute(last))
                }
            }
        }
        typicalStart = Self.median(firstMinutes)
        typicalEnd = Self.median(lastMinutes)
        var hours = Array(repeating: 0, count: 24)
        var weekdays = Array(repeating: 0, count: 7)
        for entry in selected {
            let start = entry.startedAt
            let span = Self.wallTime(entry)
            let end = start.addingTimeInterval(span)
            var at = start
            var credited = 0
            while at < end {
                guard let hour = calendar.dateInterval(of: .hour, for: at), hour.end > at else { break }
                let next = min(hour.end, end)
                let through = Int((next.timeIntervalSince(start) / span * Double(entry.seconds)).rounded())
                let share = through - credited
                let hourIndex = calendar.component(.hour, from: at)
                let weekday = calendar.component(.weekday, from: at) - 1
                hours[hourIndex] += share
                weekdays[weekday] += share
                grid[weekday][hourIndex] += share
                credited = through
                at = next
            }
        }
        hourly = hours
        hoursByWeekday = grid
        let firstWeekday = calendar.component(.weekday, from: bounds.start) - 1
        weekdayAverages = weekdays.enumerated().map { index, value in
            let days = count / 7 + ((index - firstWeekday + 7) % 7 < count % 7 ? 1 : 0)
            return days > 0 ? Int((Double(value) / Double(days)).rounded()) : 0
        }

        // IDs keep same-named tasks distinct. Old unlinked blocks are grouped by their recorded title.
        tasks = Self.groups(selected, key: { $0.taskID.map { "id:" + $0 } ?? "name:" + $0.title.lowercased() },
                            name: { $0.title })
        let groupedSubjects = Self.groups(selected, key: { $0.insightSubject.map { "subject:" + $0.lowercased() } ?? "none" },
                                          name: { $0.insightSubject ?? "No subject" })
        subjects = groupedSubjects.contains { $0.id != "none" } ? groupedSubjects : []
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
