import Foundation

extension FocusEntry {
    var moodRating: Int? {
        guard let value = localMood ?? desktopContext?.mood, (1...10).contains(value) else { return nil }
        return value
    }

    // A gap between verified stretches is a pause followed by a resume.
    // Unrecorded time in legacy entries is never treated as an interruption.
    var resumedPauses: Int? { recordedStretches.map { $0.count - 1 } ?? importedPauseCount }
}

enum DayPart: Int, CaseIterable {
    case morning, afternoon, evening, night

    init(hour: Int) {
        switch hour {
        case 5..<12: self = .morning
        case 12..<17: self = .afternoon
        case 17..<22: self = .evening
        default: self = .night
        }
    }
}

enum LengthBand: Int, CaseIterable {
    case short, halfHour, threeQuarters, hour, long

    init(seconds: Int) {
        switch Int((Double(seconds) / 60).rounded()) {
        case ..<30: self = .short
        case ..<45: self = .halfHour
        case ..<60: self = .threeQuarters
        case ..<90: self = .hour
        default: self = .long
        }
    }
}

// Keep iPhone pauses separate from the broader interruption counts in desktop exports.
struct FocusQuality {
    enum Source {
        case desktop, phone

        func count(_ entry: FocusEntry) -> Int? {
            switch self {
            case .desktop: return entry.desktopContext?.interruptions
            case .phone: return entry.resumedPauses
            }
        }
    }

    struct Sample {
        let entry: FocusEntry
        let count: Int
    }

    struct Summary {
        let samples: [Sample]
        let events: Double
        let seconds: Int
        var rate: Double { events * 3600 / Double(seconds) }

        init(_ samples: [Sample]) {
            self.samples = samples
            events = samples.reduce(0.0) { $0 + Double($1.count) }
            seconds = samples.reduce(0) { $0 + $1.entry.seconds }
        }
    }

    let source: Source
    let current: Summary
    let previousRate: Double?
    let uninterrupted: [FocusEntry]
    let longest: FocusEntry?
    let bestPart: (DayPart, Summary)?
    let bestLength: (LengthBand, Summary)?

    init?(source: Source, selected: [FocusEntry], previous: [FocusEntry], calendar: Calendar) {
        func samples(_ entries: [FocusEntry]) -> [Sample] {
            entries.compactMap { entry in
                guard entry.seconds >= 300, let count = source.count(entry), count >= 0 else { return nil }
                return Sample(entry: entry, count: count)
            }
        }
        let eligible = samples(selected)
        guard eligible.count >= 5 else { return nil }
        self.source = source
        let now = Summary(eligible)
        current = now
        let prior = samples(previous)
        if prior.count >= 5 {
            let rate = Summary(prior).rate
            previousRate = (rate * 10).rounded() == (now.rate * 10).rounded() ? nil : rate
        } else {
            previousRate = nil
        }
        uninterrupted = eligible.filter { $0.count == 0 }.map(\.entry)
        longest = uninterrupted.max { $0.seconds < $1.seconds }

        // Same evidence thresholds and stronger-sample tie break as desktop whatWorks.
        func steadiest<K: CaseIterable & Hashable>(_ key: (Sample) -> K) -> (K, Summary)? {
            guard now.events >= 5 else { return nil }
            let groups = Dictionary(grouping: eligible, by: key)
            var best: (K, Summary)?
            var qualifying = 0
            for kind in K.allCases {
                guard let group = groups[kind], group.count >= 5 else { continue }
                let value = Summary(group)
                guard value.seconds >= 7200 else { continue }
                qualifying += 1
                if let other = best?.1, value.rate > other.rate ||
                    (value.rate == other.rate && group.count <= other.samples.count) { continue }
                best = (kind, value)
            }
            guard qualifying >= 2, let best, best.1.rate <= now.rate * 0.75 else { return nil }
            return best
        }
        bestPart = steadiest { DayPart(hour: calendar.component(.hour, from: $0.entry.startedAt)) }
        bestLength = steadiest { LengthBand(seconds: $0.entry.seconds) }
    }
}

struct MoodTrend {
    struct Day: Identifiable {
        let id: Date
        let entries: [FocusEntry]
        let average: Double
        let count: Int
    }

    let entries: [FocusEntry]
    let average: Double
    let days: [Day]
    let highest: (part: DayPart, average: Double, overall: Double, entries: [FocusEntry])?

    init?(_ selected: [FocusEntry], calendar: Calendar) {
        let rated = selected.filter { $0.moodRating != nil }.sorted { $0.startedAt > $1.startedAt }
        guard !rated.isEmpty else { return nil }
        entries = rated
        func sum(_ group: [FocusEntry]) -> Int { group.reduce(0) { $0 + ($1.moodRating ?? 0) } }
        average = Double(sum(rated)) / Double(rated.count)

        // Seven local calendar days, weighted by rating. Missing days have no point.
        let grouped = Dictionary(grouping: rated) { calendar.startOfDay(for: $0.startedAt) }
        var result: [Day] = []
        var first = 0, running = 0, count = 0
        for (date, group) in grouped.sorted(by: { $0.key < $1.key }) {
            let start = calendar.date(byAdding: .day, value: -6, to: date).map { calendar.startOfDay(for: $0) } ?? date
            while first < result.count, result[first].id < start {
                running -= sum(result[first].entries)
                count -= result[first].entries.count
                first += 1
            }
            running += sum(group)
            count += group.count
            result.append(Day(id: date, entries: group, average: Double(running) / Double(count), count: count))
        }
        days = result

        let eligible = rated.filter { $0.seconds >= 300 }
        let groups = Dictionary(grouping: eligible) { DayPart(hour: calendar.component(.hour, from: $0.startedAt)) }
        let ranked = DayPart.allCases.compactMap { part -> (DayPart, Double, [FocusEntry])? in
            guard let group = groups[part], group.count >= 5 else { return nil }
            return (part, Double(sum(group)) / Double(group.count), group)
        }.sorted { $0.1 == $1.1 ? $0.2.count > $1.2.count : $0.1 > $1.1 }
        if ranked.count >= 2, let best = ranked.first,
           best.1 >= Double(sum(eligible)) / Double(eligible.count) + 0.5 {
            highest = (best.0, best.1, Double(sum(eligible)) / Double(eligible.count), best.2)
        } else {
            highest = nil
        }
    }
}
