import Foundation

struct TaskPace {
    struct Sample: Identifiable {
        let task: FocusTask
        let group: FocusInsights.Group
        var id: String { task.id }
        var ratio: Double { Double(group.seconds) / (Double(task.minutes) * 60) }

        var subject: String? {
            if let subject = FocusEntry.subject(in: task.title) { return subject }
            guard let first = group.entries.first?.insightSubject,
                  group.entries.dropFirst().allSatisfy({ $0.insightSubject?.caseInsensitiveCompare(first) == .orderedSame }) else { return nil }
            return first
        }
    }

    struct Subject: Identifiable {
        let name: String
        let medianRatio: Double
        let samples: [Sample]
        var id: String { SavedSubject.key(name) }
    }

    let samples: [Sample]
    let subjects: [Subject]
    let medianRatio: Double
    let underTarget: Int
    let overTarget: Int
    var nearTarget: Int { samples.count - underTarget - overTarget }

    init?(tasks: [FocusTask], recorded: [FocusEntry], firstDay: Date?, lastDay: Date, zone: TimeZone) {
        guard tasks.count >= 5 else { return nil }
        let first = firstDay.map { Journal.dayKey($0, zone: zone) }
        let last = Journal.dayKey(lastDay, zone: zone)
        let finished = tasks.filter { task in
            guard task.done, task.routineID == nil, (1...720).contains(task.minutes), let day = task.day else { return false }
            return day <= last && (first.map { day >= $0 } ?? true)
        }
        guard finished.count >= 5 else { return nil }

        let byID = Dictionary(finished.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var sessions: [String: [FocusEntry]] = [:]
        for entry in recorded {
            if let id = entry.taskID, byID[id] != nil { sessions[id, default: []].append(entry) }
        }
        let eligible: [FocusInsights.Group] = sessions.compactMap { id, entries in
            guard let task = byID[id] else { return nil }
            let seconds = entries.reduce(0) { $0 + $1.seconds }
            guard seconds >= 300 else { return nil }
            return FocusInsights.Group(id: id, name: task.title, entries: entries.sorted { $0.startedAt > $1.startedAt },
                                       seconds: seconds)
        }
        guard eligible.count >= 5 else { return nil }
        samples = FocusInsights.distinguishingSameNamedTasks(eligible).compactMap { group in
            byID[group.id].map { Sample(task: $0, group: group) }
        }.sorted {
            if $0.task.day != $1.task.day { return ($0.task.day ?? "") > ($1.task.day ?? "") }
            if $0.task.title != $1.task.title { return $0.task.title.localizedStandardCompare($1.task.title) == .orderedAscending }
            return $0.id < $1.id
        }
        let ratios = samples.map(\.ratio)
        medianRatio = Self.median(ratios)
        underTarget = ratios.filter { $0 < 0.9 - 1e-9 }.count
        overTarget = ratios.filter { $0 > 1.1 + 1e-9 }.count
        let grouped = Dictionary(grouping: samples, by: { $0.subject.map(SavedSubject.key) })
        let eligibleSubjects: [Subject] = grouped.values.compactMap { members in
            guard members.count >= 3, let name = members.first?.subject else { return nil }
            return Subject(name: name, medianRatio: Self.median(members.map(\.ratio)), samples: members)
        }.sorted {
            let lhs = abs($0.medianRatio - 1), rhs = abs($1.medianRatio - 1)
            if lhs != rhs { return lhs > rhs }
            if $0.samples.count != $1.samples.count { return $0.samples.count > $1.samples.count }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        subjects = eligibleSubjects.count > 1 ? Array(eligibleSubjects.prefix(6)) : []
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        let value = sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
        // Use the desktop report's 0.05 precision for both the headline and subjects.
        return (value * 20).rounded() / 20
    }
}
