import Foundation

extension Journal {
    /// Applies a command from outside the app's screens and returns the reply
    /// to speak or show. A command that can't apply throws and changes nothing.
    /// A Live Activity button names its session, because it can still be on
    /// screen, or already tapped, when another task takes over.
    mutating func perform(_ command: FocusCommand, session: String? = nil, at now: Date) throws -> String {
        if case let .start(title, minutes) = command { return try start(title, minutes: minutes, at: now) }
        guard let focus = active else { throw FocusCommandIssue.noSession }
        guard session == nil || session == focus.id else { throw FocusCommandIssue.replaced }
        let ended = focus.endDate(at: now) != nil

        switch command {
        case .start: break
        case .pause, .resume:
            guard !ended else { throw FocusCommandIssue.needsReview }
            var paused = false
            if case .paused = focus.clock { paused = true }
            // A repeated tap on a stale button must not undo the first one.
            if paused == (command == .resume) { active?.pauseOrResume(at: now) }
            let left = Self.spoken(focus.remaining(at: now))
            return command == .pause ? "Paused with \(left) left." : "Focusing, \(left) left."
        case .extend:
            // The bell can still be extended, as on the Review screen.
            if case .finished = focus.clock { throw FocusCommandIssue.needsReview }
            guard focus.canExtend else { throw FocusCommandIssue.atLimit }
            active?.extendFiveMinutes(at: now)
            return "Added 5 minutes. \(Self.spoken(active?.remaining(at: now) ?? 0)) left."
        case .finish:
            if !ended { finish(at: now) }
            return "Your session is ready to save."
        }
        return ""
    }

    private mutating func start(_ request: String?, minutes: Int?, at now: Date) throws -> String {
        if let active {
            guard active.endDate(at: now) == nil else { throw FocusCommandIssue.needsReview }
            return "You already have a session open."
        }
        if let minutes, !(1...720).contains(minutes) { throw FocusCommandIssue.invalidMinutes }
        let day = Self.dayKey(now)
        let draft = TaskDraft(request ?? "")

        if !draft.title.isEmpty {
            let length = minutes ?? draft.minutes
            if let task = openTask(titled: draft.title, on: day) {
                if task.day != day { moveTask(task.id, to: .today, at: now) }
                begin(taskID: task.id, minutes: length, at: now)
            } else {
                addTask(title: draft.title, minutes: length ?? 25, steps: [], startImmediately: true, now: now)
            }
        } else if let next = selected(on: day) {
            begin(taskID: next.id, minutes: minutes, at: now)
        } else if let earlier = continuation(on: day) {
            continueTask(taskID: earlier.id, minutes: minutes, at: now)
        } else {
            addTask(title: "Free focus", minutes: minutes ?? 25, steps: [], startImmediately: true, now: now)
        }
        guard let active else { throw FocusCommandIssue.unavailable }
        return "Focusing for \(Self.spoken(active.remaining(at: now)))."
    }

    /// Prefers today's task, then the first open one with that name. A spoken
    /// name may leave out the subject shown in front of the task.
    private func openTask(titled name: String, on day: String) -> FocusTask? {
        func matches(_ title: String) -> Bool { title.caseInsensitiveCompare(name) == .orderedSame }
        let open = tasks.filter { !$0.done }
        let exact = open.filter { matches($0.title) }
        let found = exact.isEmpty ? open.filter { matches(FocusEntry.taskHeading(for: $0.title).task) } : exact
        return found.first { $0.day == day } ?? found.first
    }

    private static func spoken(_ seconds: TimeInterval) -> String {
        let total = Int(ceil(max(0, seconds)))
        guard total >= 60 else { return total == 1 ? "1 second" : "\(total) seconds" }
        let minutes = Int((Double(total) / 60).rounded())
        let hours = minutes / 60
        let rest = minutes % 60
        let hourText = hours == 1 ? "1 hour" : "\(hours) hours"
        let minuteText = rest == 1 ? "1 minute" : "\(rest) minutes"
        if hours == 0 { return minuteText }
        return rest == 0 ? hourText : hourText + " " + minuteText
    }
}
