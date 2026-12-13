import Foundation

enum TaskDestination: String, CaseIterable {
    case today = "Today", tomorrow = "Tomorrow", later = "Later"

    func day(relativeTo now: Date, calendar: Calendar = .current) -> String? {
        switch self {
        case .today: return Journal.dayKey(now, zone: calendar.timeZone)
        case .tomorrow:
            let next = calendar.startOfDay(for: now)
            return calendar.date(byAdding: .day, value: 1, to: next).map { Journal.dayKey($0, zone: calendar.timeZone) }
        case .later: return nil
        }
    }
}

/// Reads a time target at the end of a newly typed title, using Deep's desktop notation.
struct TaskDraft {
    static let presets = [5, 15, 45, 90]
    let title: String
    let minutes: Int?
    let editableTitle: String
    let typedSubject: String?

    private static let target = try! NSRegularExpression(
        pattern: #"\s+(?:(\d{1,2})\s?h(?:rs?|ours?)?(?:\s?(\d{1,2})(?:\s?m(?:ins?|inutes?)?)?)?|(\d{1,3})\s?m(?:ins?|inutes?)?)$"#,
        options: .caseInsensitive)

    // Convert a final #subject to the same title format used by Insights,
    // Reminders and desktop imports. Quoting the whole title keeps it literal.
    private static let tag = try! NSRegularExpression(pattern: #"\s+#([\p{L}][\p{L}\p{M}\p{N}_-]*)$"#)

    init(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let (name, duration) = Self.splitDuration(text)
        if let tag = Self.tag.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
           let suffix = Range(tag.range, in: name), let label = Range(tag.range(at: 1), in: name),
           name[label].utf16.count <= 48, FocusEntry.subject(in: name) == nil {
            let before = String(name[..<suffix.lowerBound])
            let (task, earlier) = Self.splitDuration(before)
            let body = duration == nil ? task : before
            typedSubject = String(name[label])
            editableTitle = body
            title = "\(name[label]) — \(Self.unquoted(body))"
            minutes = duration ?? earlier
        } else {
            typedSubject = nil
            editableTitle = name
            title = Self.unquoted(name)
            minutes = duration
        }
    }

    /// Use the same subject prefix as Insights. A complete shorthand title
    /// takes precedence over the optional subject field.
    func title(in subject: String) -> String? {
        guard !title.isEmpty else { return nil }
        let name = SavedSubject.clean(subject)
        guard !name.isEmpty, FocusEntry.subject(in: title) == nil else { return title }
        let combined = "\(name) — \(title)"
        return FocusEntry.subject(in: combined) == name ? combined : nil
    }

    private static func splitDuration(_ text: String) -> (String, Int?) {
        let range = NSRange(text.startIndex..., in: text)
        if let match = target.firstMatch(in: text, range: range), let suffix = Range(match.range, in: text) {
            func number(_ index: Int) -> Int {
                Range(match.range(at: index), in: text).flatMap { Int(text[$0]) } ?? 0
            }
            let total = number(1) * 60 + number(2) + number(3)
            if total > 0 {
                return (String(text[..<suffix.lowerBound]), min(total, 720))
            }
        }
        return (text, nil)
    }

    private static func unquoted(_ text: String) -> String {
        guard text.count > 2, (text.first == "\"" && text.last == "\"") || (text.first == "“" && text.last == "”")
        else { return text }
        let inside = text.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        return inside.isEmpty ? text : inside
    }
}

struct TaskStep: Codable, Equatable {
    var text: String
    var done: Bool
}

struct FocusTask: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var day: String?
    var minutes: Int
    var steps: [TaskStep]
    var done: Bool
    var note: String? = nil
    var link: String? = nil
    var dueDay: String? = nil
    var routineID: String? = nil

    func isEarlier(than today: String) -> Bool {
        day.map { $0 < today } ?? false
    }
}

struct FocusRun: Codable, Equatable {
    let start: Date
    let end: Date
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct FocusStretch: Equatable {
    let interval: FocusRun
    let seconds: Int
}

struct DesktopSessionContext: Codable, Equatable {
    var mood: Int?
    var interruptions: Int?
}

struct FocusEntry: Codable, Identifiable, Equatable {
    var id: String
    var taskID: String?
    var title: String
    var startedAt: Date
    var endedAt: Date
    var seconds: Int
    var note: String?
    var pickupAt: Date? = nil
    var targetSeconds: Int? = nil
    var subject: String? = nil
    var runs: [FocusRun]? = nil
    var desktopContext: DesktopSessionContext? = nil
    var localMood: Int? = nil
    // A reflection belongs to History. Only the pickup note can appear
    // on Today, in a notification or on the next timer.
    var reflection: String? = nil
    // nil means unmeasured. Zero means Screen Time reported no full minute.
    var offTaskMinutes: Int? = nil

    // CSV stores a count but cannot reconstruct the timestamps of pauses.
    var importedPauseCount: Int? = nil

    var verifiedRuns: [FocusRun]? {
        guard let runs, !runs.isEmpty else { return nil }
        var previous = startedAt
        var duration: TimeInterval = 0
        for run in runs {
            guard run.start >= previous, run.end <= endedAt, run.end > run.start else { return nil }
            duration += run.duration
            previous = run.end
        }
        // Saved seconds are whole, while the timer records fractions of a second.
        return abs(duration - Double(seconds)) < 1.001 ? runs : nil
    }

    var recordedStretches: [FocusStretch]? {
        guard let runs = verifiedRuns, let first = runs.first else { return nil }
        if runs.count == 1 { return [FocusStretch(interval: first, seconds: seconds)] }
        var intervals = [first]
        for run in runs.dropFirst() {
            if let last = intervals.last, last.end == run.start {
                intervals[intervals.count - 1] = FocusRun(start: last.start, end: run.end)
            } else {
                intervals.append(run)
            }
        }
        // The timer saves whole seconds. Assign them cumulatively so the displayed stretches add up.
        let duration = intervals.reduce(0) { $0 + $1.duration }
        var elapsed: TimeInterval = 0
        var credited = 0
        return intervals.map { interval in
            elapsed += interval.duration
            let through = Int((elapsed / duration * Double(seconds)).rounded())
            let stretch = FocusStretch(interval: interval, seconds: through - credited)
            credited = through
            return stretch
        }
    }

    // JavaScript's whitespace includes a pasted byte-order mark and excludes NEL and zero-width space.
    private static let subjectSpace = #"[\p{Zs}\x09-\x0D\u2028\u2029\uFEFF]"#
    private static let subjectSeparator = try! NSRegularExpression(pattern: subjectSpace + "+[—–-]" + subjectSpace + "+")

    // Desktop Deep recognizes a subject before the first spaced dash in a task name.
    static func subject(in title: String) -> String? {
        guard let match = subjectSeparator.firstMatch(in: title, range: NSRange(location: 0, length: title.utf16.count)) else { return nil }
        // The separator has already consumed the trailing whitespace.
        let beforeDash = String(decoding: title.utf16.prefix(match.range.location), as: UTF16.self)
        let prefix = String(beforeDash.unicodeScalars.drop { scalar in
            switch scalar.value {
            case 0x09...0x0D, 0x2028, 0x2029, 0xFEFF: return true
            default: return scalar.properties.generalCategory == .spaceSeparator
            }
        })
        return !prefix.isEmpty && prefix.utf16.count <= 48 ? prefix : nil
    }

    /// Split only the recognized subject prefix for display. Keep the full
    /// stored title for the timer, VoiceOver, history and exports.
    static func taskHeading(for title: String) -> (subject: String?, task: String) {
        guard let name = subject(in: title),
              let match = subjectSeparator.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) else {
            return (nil, title)
        }
        let task = String(decoding: title.utf16.dropFirst(NSMaxRange(match.range)), as: UTF16.self)
        return task.isEmpty ? (nil, title) : (name, task)
    }

    var insightSubject: String? {
        if let saved = subject?.trimmingCharacters(in: .whitespacesAndNewlines), !saved.isEmpty { return saved }
        return Self.subject(in: title)
    }
}

struct DailyFocusTotal: Identifiable {
    let day: Date
    let seconds: Int
    var id: Date { day }

    static func lastSevenDays(ending date: Date, calendar: Calendar,
                              entriesByDay: [Date: [FocusEntry]]) -> [Self] {
        let today = calendar.startOfDay(for: date)
        return (-6...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let start = calendar.startOfDay(for: day)
            let seconds = (entriesByDay[start] ?? []).reduce(0) { total, entry in
                total + (entry.startedAt <= date ? max(0, entry.seconds) : 0)
            }
            return Self(day: start, seconds: seconds)
        }
    }
}

struct ActiveFocus: Codable, Equatable, Identifiable {
    enum Clock: Codable, Equatable {
        case running(until: Date)
        case paused(remaining: TimeInterval)
        case finished(at: Date, remaining: TimeInterval)
    }

    var id = UUID().uuidString
    let taskID: String
    let title: String
    let startedAt: Date
    var pickupEntryID: String?
    private(set) var targetSeconds: Int
    var clock: Clock
    private var recording: Recording?

    private struct Recording: Codable, Equatable {
        var runs: [FocusRun] = []
        var runningSince: Date?

        mutating func stop(at date: Date) {
            if let start = runningSince, date > start { runs.append(FocusRun(start: start, end: date)) }
            runningSince = nil
        }
    }

    init(task: FocusTask, minutes: Int? = nil, now: Date) {
        taskID = task.id
        title = task.title
        startedAt = now
        targetSeconds = (minutes ?? task.minutes) * 60
        clock = .running(until: now.addingTimeInterval(Double(targetSeconds)))
        recording = Recording(runningSince: now)
    }

    mutating func freezeForRestore(at exportedAt: Date) throws {
        guard (1...43_200).contains(targetSeconds), JournalRecovery.valid(startedAt),
              recording?.runs.allSatisfy({ JournalRecovery.valid($0.start) && JournalRecovery.valid($0.end) && $0.start <= $0.end }) ?? true,
              recording?.runningSince.map(JournalRecovery.valid) ?? true else { throw RecoveryIssue.invalid }
        switch clock {
        case let .running(until):
            guard JournalRecovery.valid(until) else { throw RecoveryIssue.invalid }
            if until > exportedAt { pauseOrResume(at: exportedAt) }
            else { recording?.stop(at: until); clock = .finished(at: until, remaining: 0) }
        case let .paused(seconds):
            guard (0...Double(targetSeconds)).contains(seconds) else { throw RecoveryIssue.invalid }
        case let .finished(end, seconds):
            guard JournalRecovery.valid(end), (0...Double(targetSeconds)).contains(seconds) else { throw RecoveryIssue.invalid }
        }
    }

    var canExtend: Bool {
        if case .finished = clock { return false }
        return targetSeconds <= 12 * 3600 - 300
    }

    mutating func extendFiveMinutes(at now: Date) {
        guard canExtend else { return }
        switch clock {
        case let .running(until):
            // If the bell already rang, count the new five minutes from the
            // tap. Time spent at Review is never credited as focused work.
            if now > until {
                recording?.stop(at: until)
                recording?.runningSince = now
            }
            clock = .running(until: max(now, until).addingTimeInterval(300))
        case let .paused(remaining):
            clock = .paused(remaining: remaining + 300)
        case .finished:
            return
        }
        targetSeconds += 300
    }

    func remaining(at now: Date) -> TimeInterval {
        let value: TimeInterval
        switch clock {
        case let .running(until): value = until.timeIntervalSince(now)
        case let .paused(remaining), let .finished(_, remaining): value = remaining
        }
        return min(Double(targetSeconds), max(0, value))
    }

    func completedFraction(at now: Date) -> Double {
        guard targetSeconds > 0 else { return 0 }
        return (Double(targetSeconds) - remaining(at: now)) / Double(targetSeconds)
    }

    func endDate(at now: Date) -> Date? {
        switch clock {
        case let .running(until) where until <= now: return until
        case let .finished(at, _): return at
        default: return nil
        }
    }

    mutating func pauseOrResume(at now: Date) {
        guard endDate(at: now) == nil else { return }
        switch clock {
        case .running:
            recording?.stop(at: now)
            clock = .paused(remaining: remaining(at: now))
        case let .paused(remaining):
            recording?.runningSince = now
            clock = .running(until: now.addingTimeInterval(remaining))
        case .finished: return
        }
    }

    mutating func finish(at now: Date) {
        guard endDate(at: now) == nil else { return }
        recording?.stop(at: now)
        clock = .finished(at: now, remaining: remaining(at: now))
    }

    func entry(at now: Date, note: String) -> FocusEntry {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // A manual clock correction should never create an un-restorable entry.
        let end = max(startedAt, endDate(at: now) ?? now)
        var captured = recording
        captured?.stop(at: end)
        return FocusEntry(id: id, taskID: taskID, title: title, startedAt: startedAt,
                          endedAt: end,
                          seconds: Int(Double(targetSeconds) - remaining(at: now)),
                          note: text.isEmpty ? nil : text, targetSeconds: targetSeconds,
                          subject: FocusEntry.subject(in: title), runs: captured?.runs)
    }
}

extension FocusShieldWindow {
    init?(_ focus: ActiveFocus?, at now: Date) {
        guard case let .running(deadline) = focus?.clock else { return nil }
        self.init(deadline: deadline, at: now)
    }
}

struct Journal: Codable, Equatable {
    var version = 1
    var tasks: [FocusTask] = []
    var sessions: [FocusEntry] = []
    var selectedID: String?
    var lastUnfinishedEntryID: String?
    var reminders: ReminderSettings?
    var calendarEnabled: Bool?
    var windowTrial: WindowTrial?
    var active: ActiveFocus?

    static func dayKey(_ date: Date, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    func openTasks(on day: String?) -> [FocusTask] {
        tasks.filter { !$0.done && $0.day == day }
    }

    // Only publish a title after explicit opt-in. Widget taps look up private
    // notes and checklist steps in the journal after the app has opened.
    var pickupWidgetState: PickupWidgetState { pickupWidgetState(showTitles: false) }

    func pickupWidgetState(showTitles: Bool) -> PickupWidgetState {
        if let active {
            let title = showTitles ? active.title : ""
            switch active.clock {
            case let .running(until):
                return .running(title: title, until: until, targetSeconds: active.targetSeconds)
            case let .paused(remaining):
                return .paused(title: title, seconds: Int(ceil(remaining)), targetSeconds: active.targetSeconds)
            case .finished: return .review(title: title)
            }
        }
        let openIDs = Set(tasks.lazy.filter { !$0.done }.map(\.id))
        let openEntries = sessions.lazy.filter { $0.taskID.map(openIDs.contains) == true }
        guard let entry = openEntries.first(where: { $0.id == lastUnfinishedEntryID }) ?? openEntries.max(by: { $0.endedAt < $1.endedAt }),
              let task = tasks.first(where: { $0.id == entry.taskID }) else { return .empty }
        return .ready(entryID: entry.id, title: showTitles ? task.title : "", note: nil)
    }

    mutating func continueFromWidget(entryID: String, at now: Date) {
        // A delayed widget refresh must never start a different task or replace a running timer.
        guard case let .ready(current, _, _) = pickupWidgetState, current == entryID,
              let taskID = sessions.first(where: { $0.id == current })?.taskID else { return }
        startPlannedTask(taskID, from: current, at: now)
    }

    mutating func bringForward(taskID: String, to day: String) {
        guard let row = tasks.firstIndex(where: { $0.id == taskID && !$0.done && $0.isEarlier(than: day) }) else { return }
        tasks[row].day = day
        selectedID = taskID
    }

    func selected(on day: String) -> FocusTask? {
        let open = openTasks(on: day)
        return open.first { $0.id == selectedID } ?? open.first
    }

    func continuation(on day: String) -> FocusTask? {
        guard active == nil else { return nil }
        let earlier = tasks.filter { !$0.done && $0.isEarlier(than: day) }
        guard let newestDay = earlier.compactMap(\.day).max() else { return nil }
        let ids = Set(earlier.map(\.id))
        let lastWorked = sessions.lazy.filter { entry in
            entry.taskID.map(ids.contains) == true
        }.max { $0.endedAt < $1.endedAt }
        if let id = lastWorked?.taskID { return earlier.first { $0.id == id } }
        guard openTasks(on: day).isEmpty else { return nil }
        return earlier.first { $0.day == newestDay && $0.id == selectedID }
            ?? earlier.last { $0.day == newestDay }
    }

    mutating func continueTask(taskID: String, minutes: Int?, at now: Date) {
        let day = Self.dayKey(now)
        guard let task = continuation(on: day), task.id == taskID,
              (1...720).contains(minutes ?? task.minutes) else { return }
        bringForward(taskID: taskID, to: day)
        begin(taskID: taskID, minutes: minutes, at: now)
    }

    func savedSessions(for task: FocusTask) -> [FocusEntry] {
        let identified = sessions.filter { $0.taskID == task.id }
        // A title can identify old, unlinked entries only when it identifies one task.
        guard identified.isEmpty, !tasks.contains(where: {
            $0.id != task.id && $0.title.caseInsensitiveCompare(task.title) == .orderedSame
        }) else { return identified }
        return sessions.filter { $0.taskID == nil && $0.title.caseInsensitiveCompare(task.title) == .orderedSame }
    }

    func pickup(for task: FocusTask, from savedSessions: [FocusEntry]? = nil) -> String {
        if let active, active.taskID == task.id, let source = active.pickupEntryID,
           let entry = sessions.first(where: { $0.id == source && $0.taskID == task.id }) {
            return entry.note ?? task.steps.first(where: { !$0.done })?.text ?? task.title
        }
        let matching = savedSessions ?? self.savedSessions(for: task)
        if let step = task.steps.first(where: { !$0.done }) {
            return matching.max { $0.startedAt < $1.startedAt }?.note ?? step.text
        }
        return matching.filter { $0.note != nil }.max { $0.startedAt < $1.startedAt }?.note ?? task.title
    }

    mutating func addTask(title: String, minutes: Int, steps: [String], destination: TaskDestination = .today,
                          selectForFocus: Bool = true, startImmediately: Bool = false, initialBlockMinutes: Int? = nil, now: Date) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, (1...720).contains(minutes), !startImmediately || (active == nil && destination == .today && (1...720).contains(initialBlockMinutes ?? minutes)) else { return }
        let checklist = steps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.map { TaskStep(text: $0, done: false) }
        let task = FocusTask(id: UUID().uuidString, title: text, day: destination.day(relativeTo: now),
                             minutes: minutes, steps: checklist, done: false)
        tasks.append(task)
        if destination == .today && selectForFocus { selectedID = task.id }
        if startImmediately { begin(taskID: task.id, minutes: initialBlockMinutes, at: now) }
    }

    mutating func moveTask(_ id: String, to destination: TaskDestination, at now: Date) {
        guard active?.taskID != id, let index = tasks.firstIndex(where: { $0.id == id && !$0.done }) else { return }
        let newDay = destination.day(relativeTo: now)
        guard tasks[index].day != newDay else { return }
        var task = tasks.remove(at: index)
        task.day = newDay
        tasks.append(task)
        if selectedID == id && destination != .today { selectedID = nil }
    }

    /// A future day's first task is its default selection. Keep today's
    /// explicit selection and the relative order of all other tasks intact.
    mutating func prioritize(_ id: String, at now: Date) {
        guard let index = tasks.firstIndex(where: { $0.id == id && !$0.done }),
              let day = tasks[index].day, day >= Self.dayKey(now),
              let first = tasks.firstIndex(where: { $0.day == day && !$0.done }) else { return }
        if index != first {
            let task = tasks.remove(at: index)
            tasks.insert(task, at: first)
        }
        if day == Self.dayKey(now) { selectedID = id }
    }

    mutating func renamePlannedTask(_ id: String, title: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, active?.taskID != id,
              let row = tasks.firstIndex(where: { $0.id == id && !$0.done }) else { return }
        tasks[row].title = name
    }

    mutating func completePlannedTask(_ id: String) {
        guard active?.taskID != id, let row = tasks.firstIndex(where: { $0.id == id && !$0.done }) else { return }
        tasks[row].done = true
        clearPickupReminders(for: id)
    }

    mutating func clearPickupReminders(for taskID: String) {
        for index in sessions.indices where sessions[index].taskID == taskID && sessions[index].pickupAt != nil {
            sessions[index].pickupAt = nil
        }
    }

    mutating func cancelPickupReminder(entryID: String) {
        guard let index = sessions.firstIndex(where: { $0.id == entryID }) else { return }
        sessions[index].pickupAt = nil
    }

    mutating func attachOffTaskTime(_ reading: OffTaskLedger.Reading?, to sessionID: String) {
        guard let reading, reading.sessionID == sessionID,
              let index = sessions.lastIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].offTaskMinutes = max(0, min(reading.minutes, sessions[index].seconds / 60))
    }

    mutating func updateSessionNote(id: String, note: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        sessions[index].note = text.isEmpty ? nil : text
    }

    mutating func updateMood(id: String, rating: Int?) {
        guard let index = sessions.firstIndex(where: { $0.id == id }),
              rating.map({ (1...10).contains($0) }) ?? true else { return }
        sessions[index].localMood = rating
    }

    mutating func updateReflection(id: String, text: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sessions[index].reflection = trimmed.isEmpty ? nil : trimmed
    }

    func matchingSessions(query: String, notesOnly: Bool) -> [FocusEntry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || notesOnly else { return sessions }
        return sessions.filter { entry in
            let note = (entry.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let reflection = entry.reflection ?? ""
            return (!notesOnly || !note.isEmpty || !reflection.isEmpty) &&
                (text.isEmpty || entry.title.localizedCaseInsensitiveContains(text) || note.localizedCaseInsensitiveContains(text) ||
                 reflection.localizedCaseInsensitiveContains(text) ||
                 entry.subject?.localizedCaseInsensitiveContains(text) == true)
        }
    }

    mutating func toggleStep(taskID: String, index: Int) {
        guard let row = tasks.firstIndex(where: { $0.id == taskID }), tasks[row].steps.indices.contains(index) else { return }
        tasks[row].steps[index].done.toggle()
    }

    mutating func begin(taskID: String, minutes: Int? = nil, at now: Date) {
        guard active == nil, let task = openTasks(on: Self.dayKey(now)).first(where: { $0.id == taskID }) else { return }
        guard (1...720).contains(minutes ?? task.minutes) else { return }
        clearPickupReminders(for: taskID)
        active = ActiveFocus(task: task, minutes: minutes, now: now)
        selectedID = taskID
    }

    mutating func startPlannedTask(_ id: String, from entryID: String? = nil, at now: Date) {
        guard active == nil, let task = tasks.first(where: { $0.id == id && !$0.done }),
              (1...720).contains(task.minutes) else { return }
        moveTask(id, to: .today, at: now)
        begin(taskID: id, at: now)
        if let entryID, sessions.contains(where: { $0.id == entryID && $0.taskID == id }) {
            active?.pickupEntryID = entryID
        }
    }

    mutating func pauseOrResume(at now: Date) { active?.pauseOrResume(at: now) }

    mutating func finish(at now: Date) { active?.finish(at: now) }

    mutating func save(sessionID: String, note: String, markDone: Bool, pickupAt: Date? = nil,
                       mood: Int? = nil, firstTomorrow: Bool = false, reflection: String = "", at now: Date) {
        guard let focus = active, focus.id == sessionID, focus.endDate(at: now) != nil else { return }
        var entry = focus.entry(at: now, note: note)
        let thought = reflection.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.reflection = thought.isEmpty ? nil : thought
        if let mood, (1...10).contains(mood) { entry.localMood = mood }
        if !markDone, let pickupAt, pickupAt > now { entry.pickupAt = pickupAt }
        clearPickupReminders(for: focus.taskID)
        sessions.append(entry)
        if !markDone { lastUnfinishedEntryID = entry.id }
        if markDone, let index = tasks.firstIndex(where: { $0.id == focus.taskID }) {
            tasks[index].done = true
        }
        active = nil
        if firstTomorrow && !markDone {
            moveTask(focus.taskID, to: .tomorrow, at: now)
            prioritize(focus.taskID, at: now)
        }
    }

    mutating func switchTask(to taskID: String, note: String, at now: Date) {
        guard let focus = active, focus.taskID != taskID, focus.endDate(at: now) == nil,
              let task = openTasks(on: Self.dayKey(now)).first(where: { $0.id == taskID }) else { return }
        let entry = focus.entry(at: now, note: note)
        if entry.seconds >= 60 || entry.note != nil { sessions.append(entry) }
        clearPickupReminders(for: taskID)
        active = ActiveFocus(task: task, now: now)
        selectedID = taskID
    }
}

struct JournalFile {
    enum ReadIssue: Error { case damaged(Data), newerVersion }
    private struct Header: Decodable { let version: Int }
    let url: URL

    /// The user has reviewed a full backup and confirmed replacement. Never
    /// treat an unlock error, a newer format, or a changed file as damage.
    func replaceDamaged(_ expected: Data, with recovery: JournalRecovery) throws {
        guard recovery.replaces, recovery.original == Journal() else { throw RecoveryIssue.invalid }
        do {
            _ = try load()
            throw RecoveryIssue.changed
        } catch ReadIssue.damaged(let actual) {
            guard actual == expected else { throw RecoveryIssue.changed }
            try store(recovery.result)
        }
    }

    func load() throws -> Journal {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return Journal()
        }
        let book: Journal
        do {
            book = try JSONDecoder().decode(Journal.self, from: data)
        } catch is DecodingError {
            if let header = try? JSONDecoder().decode(Header.self, from: data), header.version != 1 {
                throw ReadIssue.newerVersion
            }
            throw ReadIssue.damaged(data)
        }
        guard book.version == 1 else { throw ReadIssue.newerVersion }
        guard JournalRecovery.isConsistent(book) else { throw ReadIssue.damaged(data) }
        #if os(iOS)
        // Upgrade journals written by earlier builds without rewriting their contents.
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
        return book
    }

    func store(_ journal: Journal) throws {
        try store(encoded: JSONEncoder().encode(journal))
    }

    func store(encoded: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoded.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

/// Review choices survive an interruption but cannot authorize notifications.
/// A plan for tomorrow is only valid on the day the user made that choice.
struct ReviewChoices: Equatable {
    var mood: Int?
    var firstTomorrow: Bool

    static func moodKey(_ id: String) -> String { "deep.reviewMood." + id }
    static func planKey(_ id: String) -> String { "deep.reviewPlan." + id }

    init(sessionID: String, drafts: [String: String], today: String) {
        mood = drafts[Self.moodKey(sessionID)].flatMap { Int($0) }.flatMap { (1...10).contains($0) ? $0 : nil }
        firstTomorrow = drafts[Self.planKey(sessionID)] == today
    }
}

/// Only changed fields are persisted. A missing key keeps the saved value,
/// while an empty string deliberately clears a field (including a rating).
struct HistoryEditDraft {
    static let entryKey = "deep.historyNoteDraft.entry"
    let entry: FocusEntry
    var note: String
    var reflection: String
    var mood: Int?

    private var noteKey: String { "deep.historyNoteDraft.text." + entry.id }
    private var reflectionKey: String { "deep.historyNoteDraft.reflection." + entry.id }
    private var moodKey: String { "deep.historyNoteDraft.mood." + entry.id }

    init(entry: FocusEntry, drafts: [String: String]) {
        self.entry = entry
        note = entry.note ?? ""
        reflection = entry.reflection ?? ""
        mood = entry.localMood
        if let text = drafts[noteKey] { note = text }
        if let text = drafts[reflectionKey] { reflection = text }
        if let rating = drafts[moodKey] {
            if rating.isEmpty { mood = nil }
            else if let value = Int(rating), (1...10).contains(value) { mood = value }
        }
    }

    var changes: [String: String] {
        var values = [String: String]()
        if note != (entry.note ?? "") { values[noteKey] = note }
        if reflection != (entry.reflection ?? "") { values[reflectionKey] = reflection }
        if mood != entry.localMood { values[moodKey] = mood.map { String($0) } ?? "" }
        if !values.isEmpty { values[Self.entryKey] = entry.id }
        return values
    }

    static func keys(for id: String, current: String?) -> [String] {
        let fields = ["text", "reflection", "mood"].map { "deep.historyNoteDraft." + $0 + "." + id }
        return current == id ? fields + [entryKey] : fields
    }
}

/// Short-lived text for crash recovery. Keys are dictionary entries, never filenames.
struct JournalDraftFile {
    let url: URL

    func contents() throws -> [String: String] {
        do { return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url)) }
        catch CocoaError.fileReadNoSuchFile { return [:] }
    }

    func update(_ changes: [String: String], removing keys: [String] = []) throws {
        let original = try contents()
        var values = original
        for key in keys { values[key] = nil }
        values.merge(changes) { _, new in new }
        guard original != values else { return }
        if values.isEmpty {
            try clear()
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(values).write(to: url, options: [.atomic, .completeFileProtection])
        #if os(iOS)
        var file = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try file.setResourceValues(policy)
        #endif
    }

    func clear() throws {
        do { try FileManager.default.removeItem(at: url) }
        catch CocoaError.fileNoSuchFile { }
    }
}

// Export a snapshot of the user's journal, independent of the Insights period.
// Device-specific EventKit identifiers and sync caches are deliberately omitted.
enum JournalExportFormat {
    case journal, sessions

    func fileName(on date: Date) -> String {
        let day = Journal.dayKey(date)
        return self == .journal ? "Deep-Journal-\(day)" : "Deep-Sessions-\(day)"
    }

    func data(from journal: Journal, at date: Date) throws -> Data {
        switch self {
        case .journal:
            var snapshot = journal
            snapshot.reminders = nil
            snapshot.calendarEnabled = nil
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(Archive(exportedAt: date, journal: snapshot))
        case .sessions:
            let dates = ISO8601DateFormatter()
            dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var csv = "\u{FEFF}Started UTC,Ended UTC,Task,Subject,Seconds,Target seconds,Mood (1-10),Reflection,Next step,Pauses,Interruptions,Off-task minutes\r\n"
            for entry in journal.sessions {
                let row: [String] = [
                    dates.string(from: entry.startedAt), dates.string(from: entry.endedAt),
                    FocusEntry.taskHeading(for: entry.title).task, entry.insightSubject ?? "",
                    String(entry.seconds), number(entry.targetSeconds), number(entry.moodRating),
                    entry.reflection ?? "", entry.note ?? "", number(entry.resumedPauses),
                    number(entry.desktopContext?.interruptions), number(entry.offTaskMinutes)
                ]
                csv += row.map(cell).joined(separator: ",") + "\r\n"
            }
            return Data(csv.utf8)
        }
    }

    private struct Archive: Encodable {
        let format = "Deep Journal"
        let version = 1
        let timestampUnit = "milliseconds since 1970 UTC"
        let exportedAt: Date
        let journal: Journal
    }

    private func number(_ value: Int?) -> String { value.map { String($0) } ?? "" }

    private func cell(_ value: String) -> String {
        // A quoted field can still be interpreted as a formula by a spreadsheet.
        let first = value.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" }).first
        let prefix = first.map { "=+-@＝＋－＠".contains($0) } == true ? "'" : ""
        return "\"" + prefix + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// One alert follows the active deadline. Returning to Deep should leave a
/// matching pending request alone, especially close to the end of a block.
struct CompletionAlertPlan: Equatable {
    let sessionID: String
    let deadline: Date

    init?(_ focus: ActiveFocus?, enabled: Bool, now: Date) {
        guard enabled, let focus, case let .running(until) = focus.clock, until > now else { return nil }
        sessionID = focus.id
        deadline = until
    }

    func matches(session: String?, scheduled: Date?) -> Bool {
        guard session == sessionID, let scheduled else { return false }
        return abs(deadline.timeIntervalSince(scheduled)) < 0.5
    }
}

/// Reserve notification slots for the focus deadline and the independent test.
/// Keep later reminders in the journal for reconciliation on the next launch.
struct PickupSchedule {
    static let limit = 62
    let upcoming: [(id: String, date: Date)]
    let deferred: Int

    init(_ entries: [FocusEntry], now: Date) {
        let future = entries.compactMap { entry -> (id: String, date: Date)? in
            guard let date = entry.pickupAt, date > now else { return nil }
            return (entry.id, date)
        }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        upcoming = Array(future.prefix(Self.limit))
        deferred = future.count - upcoming.count
    }
}

/// Confirmation is bound to the item and live block that were on screen.
struct TaskRemoval: Identifiable {
    let task: FocusTask
    let sessionID: String?
    var id: String { task.id }

    init(_ task: FocusTask, active: ActiveFocus?) {
        self.task = task
        sessionID = active?.taskID == task.id ? active?.id : nil
    }
}

extension Journal {
    @discardableResult
    mutating func removeTask(_ selection: TaskRemoval) -> Bool {
        let id = selection.id
        guard let index = tasks.firstIndex(where: { $0.id == id }),
              tasks[index] == selection.task,
              TaskRemoval(tasks[index], active: active).sessionID == selection.sessionID else { return false }
        if selection.sessionID != nil { active = nil }
        if selectedID == id { selectedID = nil }
        if sessions.contains(where: { $0.id == lastUnfinishedEntryID && $0.taskID == id }) {
            lastUnfinishedEntryID = nil
        }
        clearPickupReminders(for: id)
        reminders?.detachRemovedTask(id)
        tasks.remove(at: index)
        return true
    }
}

enum PageSwipe {
    static func step(x: Double, y: Double, startX: Double, width: Double, rtl: Bool) -> Int {
        guard startX >= 28, startX <= width - 28,
              abs(x) >= 60, abs(x) >= abs(y) * 2 else { return 0 }
        return (x < 0) != rtl ? 1 : -1
    }
}
