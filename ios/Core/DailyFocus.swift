import Foundation

/// Today's short reading uses the same date boundaries, pause definitions and
/// minimum samples as Insights. Keep the more expensive all-time work off Today.
struct DailyFocus {
    enum Reading: Equatable {
        case pauses(DayPart)
        case length(LengthBand)
        case yesterday(seconds: Int, subject: String?)
        case week(seconds: Int, days: Int)
        case last(seconds: Int, subject: String?)
    }

    let rhythm: FocusRhythm
    let focusedToday: Int
    let reading: Reading?

    init(entries: [FocusEntry], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let month = InsightPeriod.month.bounds(ending: now, first: nil, calendar: calendar).start
        let valid = entries.filter { $0.startedAt <= now && $0.seconds > 0 }
        let recent = valid.filter { $0.startedAt >= month }.sorted { $0.startedAt > $1.startedAt }
        rhythm = FocusRhythm(entries: recent, calendar: calendar)
        focusedToday = recent.reduce(0) { $0 + ($1.startedAt >= today ? $1.seconds : 0) }

        let quality = FocusQuality(source: .phone, selected: recent, previous: [], calendar: calendar)
        if let part = quality?.bestPart?.0 {
            reading = .pauses(part)
        } else if let length = quality?.bestLength?.0 {
            reading = .length(length)
        } else {
            let yesterday = recent.filter { calendar.isDate($0.startedAt, inSameDayAs: today.addingTimeInterval(-1)) }
            let start = InsightPeriod.week.bounds(ending: now, first: nil, calendar: calendar).start
            let week = recent.filter { $0.startedAt >= start }
            if focusedToday == 0, let latest = yesterday.first {
                let subject = latest.insightSubject
                let same = yesterday.allSatisfy { $0.insightSubject?.lowercased() == subject?.lowercased() }
                reading = .yesterday(seconds: yesterday.reduce(0) { $0 + $1.seconds }, subject: same ? subject : nil)
            } else if !week.isEmpty {
                let days = Set(week.map { calendar.startOfDay(for: $0.startedAt) })
                reading = .week(seconds: week.reduce(0) { $0 + $1.seconds }, days: days.count)
            } else if let last = valid.max(by: { $0.startedAt < $1.startedAt }) {
                reading = .last(seconds: last.seconds, subject: last.insightSubject)
            } else {
                reading = nil
            }
        }
    }
}

/// A projection of saved time. No extra counters to sync, reset or migrate.
struct FocusGrowth {
    struct Subject: Identifiable {
        static let levelSeconds = 5 * 3600
        let id: String
        let name: String
        let colorIndex: Int
        var seconds = 0
        var blocks = 0
        var level: Int { 1 + seconds / Self.levelSeconds }
        var secondsToNext: Int { Self.levelSeconds - seconds % Self.levelSeconds }
        var progress: Double { 1 - Double(secondsToNext) / Double(Self.levelSeconds) }
    }

    struct Badge: Identifiable {
        enum Kind { case showingUp, steady, dedicated }
        let id: Kind
        let value: Int
        let target: Int
        var earned: Bool { value >= target }
    }

    struct Petal {
        let subjectID: String?
        let colorIndex: Int?
    }

    struct SubjectCount: Identifiable, Equatable {
        let id: String?
        let name: String
        let count: Int
    }

    // Count the displayed page only. Subjects may share a palette color.
    func breakdown(for page: ArraySlice<Petal>) -> [SubjectCount] {
        let counts = Dictionary(grouping: page, by: \.subjectID).mapValues { $0.count }
        var rows = subjects.compactMap { subject -> SubjectCount? in
            guard let count = counts[subject.id] else { return nil }
            return SubjectCount(id: subject.id, name: subject.name, count: count)
        }
        if let count = counts[nil] {
            rows.append(SubjectCount(id: nil, name: "No subject", count: count))
        }
        return rows
    }

    struct Trait: Identifiable, Equatable {
        enum Kind: String { case consistency, depth, curiosity }
        let id: Kind
        let count: Int
        let step: Int
        var partial: Double = 0
        var level: Int { 1 + count / step }
        var remaining: Int { step - count % step }
        var progress: Double { (Double(count % step) + partial) / Double(step) }
    }

    let traits: [Trait]
    let seconds: Int
    let activeDays: Int
    let subjects: [Subject]
    let badges: [Badge]
    let petals: [Petal]

    init(entries: [FocusEntry], now: Date, calendar: Calendar) {
        let recorded = entries.filter { $0.seconds > 0 && $0.startedAt <= now }.sorted {
            $0.startedAt == $1.startedAt ? $0.id < $1.id : $0.startedAt < $1.startedAt
        }
        var grouped: [String: Subject] = [:]
        var days = Set<Date>()
        var total = 0, steady = 0
        var petals = [Petal]()
        for entry in recorded {
            days.insert(calendar.startOfDay(for: entry.startedAt))
            total += entry.seconds
            // A single recorded stretch on iPhone or an explicit desktop
            // count qualifies. Unknown measurements never count as zero.
            if entry.seconds >= 300, (entry.resumedPauses ?? entry.desktopContext?.interruptions) == 0 {
                steady += 1
            }
            if let name = entry.insightSubject {
                let key = SavedSubject.key(name)
                var subject = grouped[key] ?? Subject(id: key, name: SavedSubject.clean(name), colorIndex: grouped.count)
                subject.seconds += entry.seconds
                subject.blocks += 1
                grouped[key] = subject
                petals.append(Petal(subjectID: key, colorIndex: subject.colorIndex))
            } else {
                petals.append(Petal(subjectID: nil, colorIndex: nil))
            }
        }
        self.petals = petals
        seconds = total
        activeDays = days.count
        subjects = grouped.values.sorted {
            $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds
        }
        // Traits are lifetime measures. Missing a day never costs a level.
        let nextSubject = grouped.values.map(\.seconds).filter { $0 < 3600 }.max() ?? 0
        traits = [
            Trait(id: .consistency, count: days.count, step: 5),
            Trait(id: .depth, count: recorded.filter { $0.seconds >= 1800 }.count, step: 5),
            Trait(id: .curiosity, count: grouped.values.filter { $0.seconds >= 3600 }.count, step: 1,
                  partial: Double(nextSubject) / 3600)
        ]
        badges = [
            Badge(id: .showingUp, value: days.count, target: 7),
            Badge(id: .steady, value: steady, target: 5),
            Badge(id: .dedicated, value: subjects.first?.seconds ?? 0, target: 10 * 3600)
        ]
    }
}

/// The dial shows a moving section of a wheel, with one minute every three degrees.
/// Keep the pivot below the visible arc so a horizontal drag never crosses its center.
struct TaskDial {
    static let radiansPerMinute = Double.pi / 60
    static let limits = 1...720

    static func position(_ minutes: Double) -> Double {
        min(Double(limits.upperBound), max(Double(limits.lowerBound), minutes))
    }

    static func offset(from start: CGPoint, to end: CGPoint, center: CGPoint) -> Double {
        func angle(_ point: CGPoint) -> Double {
            atan2(Double(point.x - center.x), max(1, Double(center.y - point.y)))
        }
        // The numbered wheel travels with the finger underneath a fixed index.
        return (angle(start) - angle(end)) / radiansPerMinute
    }
}

/// Subject names already travel with tasks and saved focus entries. A planned
/// task makes a name reusable immediately, but it never adds time to the group.
struct SavedSubject: Identifiable, Equatable {
    let name: String
    var seconds = 0
    var id: String { Self.key(name) }

    static func clean(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func key(_ name: String) -> String { clean(name).lowercased() }

    static func choices(tasks: [FocusTask], entries: [FocusEntry], now: Date) -> [Self] {
        var groups = [String: Self]()
        func include(_ raw: String?, seconds: Int = 0) {
            guard let raw else { return }
            let name = clean(raw)
            guard !name.isEmpty, name.utf16.count <= 48 else { return }
            let id = key(name)
            if groups[id] == nil {
                // Use only names that can round-trip through the desktop title format.
                guard FocusEntry.subject(in: "\(name) — Task") == name else { return }
                groups[id] = Self(name: name)
            }
            groups[id]?.seconds += seconds
        }
        for task in tasks { include(FocusEntry.subject(in: task.title)) }
        for entry in entries where entry.startedAt <= now && entry.seconds > 0 {
            include(entry.insightSubject, seconds: entry.seconds)
        }
        return groups.values.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
