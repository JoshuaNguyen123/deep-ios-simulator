import Foundation

/// A window groups sessions by when they began. It answers "when do I start
/// work that lasts?" unlike the heatmap, which divides time across the clock.
struct FocusRhythm {
    static let minimum = 15 * 60
    struct Window {
        let hour: Int
        var regularDays = 0
        var seconds = 0
        var starts = 0
        fileprivate var cappedSeconds = 0
    }

    struct Sample {
        let entries: [FocusEntry]
        let medianSeconds: Int?
        let targets: Int
        let reached: Int
        let ratings: Int
        let mood: Double?
        let pauseCounts: Int
        let withoutPauses: Int
        let desktopCounts: Int
        let uninterrupted: Int
        let tracked: Int
        let reportedOffTask: Int

        init(_ entries: [FocusEntry]) {
            self.entries = entries
            let times = entries.map(\.seconds).sorted()
            medianSeconds = times.isEmpty ? nil : (times[(times.count - 1) / 2] + times[times.count / 2]) / 2
            var desktop = 0, steady = 0, trackedCount = 0, reported = 0
            var known = 0, met = 0, timer = 0, clean = 0, moodTotal = 0, rated = 0
            for entry in entries {
                if let target = entry.targetSeconds, target > 0 {
                    known += 1
                    if entry.seconds >= target - 30 { met += 1 }
                }
                if let value = entry.moodRating { rated += 1; moodTotal += value }
                if entry.seconds >= 300, let count = entry.desktopContext?.interruptions, count >= 0 {
                    desktop += 1
                    if count == 0 { steady += 1 }
                }
                // A missing reading is different from a tracked timer with
                // no one-minute milestone. Short timers have little exposure.
                if entry.seconds >= 300, let minutes = entry.offTaskMinutes, minutes >= 0 {
                    trackedCount += 1
                    if minutes > 0 { reported += 1 }
                }
                if entry.seconds >= 300, let count = entry.resumedPauses {
                    timer += 1
                    if count == 0 { clean += 1 }
                }
            }
            targets = known
            reached = met
            ratings = rated
            mood = rated == 0 ? nil : Double(moodTotal) / Double(rated)
            pauseCounts = timer
            withoutPauses = clean
            desktopCounts = desktop
            uninterrupted = steady
            tracked = trackedCount
            reportedOffTask = reported
        }
    }

    struct Comparison {
        let inside: Sample
        let outside: Sample
    }

    let windows: [Window]
    let startsByQuarter: [Int]
    let suggestedHour: Int?
    let initialHour: Int
    private let entries: [FocusEntry]
    private let startHours: [Int]

    init(entries: [FocusEntry], calendar: Calendar) {
        self.entries = entries
        var bins = Array(repeating: 0, count: 96)
        var hours: [Int] = []
        var windows = (0..<24).map { Window(hour: $0) }
        // A long day should not outweigh a routine. Ties favor more focus
        // (at most one hour per day), then starts in the first hour.
        var days = Array(repeating: [Date: Int](), count: 24)
        for entry in entries {
            let hour = calendar.component(.hour, from: entry.startedAt)
            let minute = calendar.component(.minute, from: entry.startedAt)
            hours.append(hour)
            bins[hour * 4 + minute / 15] += 1
            let date = calendar.startOfDay(for: entry.startedAt)
            for index in [hour, (hour + 23) % 24] {
                windows[index].starts += 1
                windows[index].seconds += entry.seconds
                guard entry.seconds >= Self.minimum else { continue }
                let day = index == 23 && hour == 0
                    ? calendar.date(byAdding: .day, value: -1, to: date).map { calendar.startOfDay(for: $0) } ?? date
                    : date
                let prior = days[index][day] ?? 0
                let credit = min(3600 - prior, entry.seconds)
                if prior == 0 { windows[index].regularDays += 1 }
                days[index][day] = prior + credit
                windows[index].cappedSeconds += credit
            }
        }
        func rank(_ w: Window) -> (Int, Int, Int, Int) {
            let starts = bins[(w.hour * 4)..<(w.hour * 4 + 4)].reduce(0, +)
            return (w.regularDays, w.cappedSeconds, starts, -w.hour)
        }
        let best = windows.max { rank($0) < rank($1) }!
        suggestedHour = best.regularDays >= 3 && entries.count >= 5 ? best.hour : nil
        initialHour = suggestedHour ?? hours.first ?? 9
        self.windows = windows
        startsByQuarter = bins
        startHours = hours
    }

    func compare(hour: Int) -> Comparison {
        var inside = [FocusEntry](), outside = [FocusEntry]()
        for (entry, start) in zip(entries, startHours) {
            if start == hour || start == (hour + 1) % 24 { inside.append(entry) }
            else { outside.append(entry) }
        }
        return Comparison(inside: Sample(inside), outside: Sample(outside))
    }
}

/// One opt-in experiment, kept in the journal. Freeze the time zone so travel
/// cannot move a completed session to a different trial day.
struct WindowTrial: Codable, Equatable {
    let hour: Int
    let firstDay: Date
    let timeZone: TimeZone

    init(hour: Int, now: Date, calendar: Calendar) {
        self.hour = min(23, max(0, hour))
        timeZone = calendar.timeZone
        let today = calendar.startOfDay(for: now)
        firstDay = calendar.component(.hour, from: now) < self.hour ? today
            : calendar.dateInterval(of: .day, for: now)!.end
    }

    struct Progress {
        let days: [Date]
        let seconds: [Int]
        let previousSeconds: [Int]
        let finished: Bool
        let currentIndex: Int?
        var completed: Int { seconds.filter { $0 > 0 }.count }
        var previous: Int { previousSeconds.filter { $0 > 0 }.count }
        var total: Int { seconds.reduce(0, +) }
    }

    func progress(entries: [FocusEntry], now: Date) -> Progress {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func day(_ offset: Int) -> Date {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: firstDay)!)
        }
        let dates = (-7...6).map(day)
        let earliest = dates[0], latest = day(8)
        var totals = Array(repeating: 0, count: 14)
        func index(_ date: Date) -> Int? {
            let h = calendar.component(.hour, from: date)
            guard h == hour || h == (hour + 1) % 24 else { return nil }
            let anchor = hour == 23 && h == 0 ? calendar.date(byAdding: .day, value: -1, to: date)! : date
            return dates.firstIndex(of: calendar.startOfDay(for: anchor))
        }
        for entry in entries where entry.startedAt >= earliest && entry.startedAt < latest &&
            entry.startedAt <= now && entry.seconds >= FocusRhythm.minimum {
            if let i = index(entry.startedAt) { totals[i] += entry.seconds }
        }
        let current = index(now).flatMap { $0 >= 7 ? $0 - 7 : nil }
        // Compare local clock hours rather than adding 7200 seconds across a DST change.
        let endDay = day(6 + (hour + 2) / 24)
        let end = calendar.date(bySettingHour: (hour + 2) % 24, minute: 0, second: 0, of: endDay,
                                matchingPolicy: .nextTime, repeatedTimePolicy: .first) ?? day(8)
        return Progress(days: Array(dates.suffix(7)), seconds: Array(totals.suffix(7)),
                        previousSeconds: Array(totals.prefix(7)), finished: now >= end, currentIndex: current)
    }
}
