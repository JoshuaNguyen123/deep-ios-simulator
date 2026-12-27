#if !DEEP_PERSONAL
import ActivityKit
import OSLog
#endif
import Foundation
import UserNotifications

enum FocusCompletionAlert {
    static let enabledKey = "deep.focusAlerts"
    static let identifier = "deep.current-focus"
    static let testIdentifier = "deep.test-notification"
    static let sessionKey = "focusSession"
    static let deadlineKey = "focusDeadline"
}

enum PickupAlert {
    static let prefix = "deep.pickup."
    static let dateKey = "pickupDate"
    static let title = "Ready to continue?"
    static let body = "Open Deep to pick up where you left off."

    static func entryID(for identifier: String) -> String? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let id = String(identifier.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }
}

@MainActor
final class SessionSignals {
    static let shared = SessionSignals()
    private var pending: Task<Void, Never>?
    private var pickupWork: Task<Void, Never>?
    private var reportedFailure: String?
    private var lastDeferred = 0

    private func scheduleCompletion(_ plan: CompletionAlertPlan?, center: UNUserNotificationCenter,
                                    reportFailure: @escaping @MainActor (String) -> Void) async {
        let identifier = FocusCompletionAlert.identifier
        guard let plan else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            reportedFailure = nil
            return
        }
        let settings = await center.notificationSettings()
        let existing = await center.pendingNotificationRequests().first { $0.identifier == identifier }
        guard plan.deadline > Date() else { return }
        do {
            guard settings.authorizationStatus != .denied, settings.authorizationStatus != .notDetermined else {
                throw CocoaError(.userCancelled)
            }
            if let existing, let stamp = existing.content.userInfo[FocusCompletionAlert.deadlineKey] as? NSNumber,
               plan.matches(session: existing.content.userInfo[FocusCompletionAlert.sessionKey] as? String,
                            scheduled: Date(timeIntervalSince1970: stamp.doubleValue)) {
                reportedFailure = nil
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Focus block complete"
            content.body = "Open Deep to save your session."
            content.sound = .default
            content.userInfo = [FocusCompletionAlert.sessionKey: plan.sessionID,
                                FocusCompletionAlert.deadlineKey: plan.deadline.timeIntervalSince1970]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, plan.deadline.timeIntervalSinceNow), repeats: false)
            // The same identifier replaces an earlier registration without a cancellation gap.
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            reportedFailure = nil
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            if reportedFailure != plan.sessionID {
                reportedFailure = plan.sessionID
                reportFailure(plan.sessionID)
            }
        }
    }

    func syncPickups(_ entries: [FocusEntry], reportFailure: @escaping @MainActor (String) -> Void) {
        let previous = pickupWork
        previous?.cancel()
        pickupWork = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            guard !Task.isCancelled else { return }
            let plan = PickupSchedule(entries, now: .now)
            if plan.deferred > 0 && lastDeferred != plan.deferred {
                reportFailure("Deep prioritizes the nearest \(PickupSchedule.limit) pickup reminders first. Open Deep again after some have arrived to schedule the rest.")
            }
            lastDeferred = plan.deferred
            let scheduledIDs = Set(plan.upcoming.map { PickupAlert.prefix + $0.id })
            let ids = Set(entries.map { PickupAlert.prefix + $0.id })
            let pending = await center.pendingNotificationRequests()
            // Remove older personal previews even if a replacement cannot be
            // scheduled. An expired reminder must never be delivered twice.
            func isObsolete(_ request: UNNotificationRequest) -> Bool {
                request.identifier.hasPrefix(PickupAlert.prefix) &&
                    (!ids.contains(request.identifier) || request.content.title != PickupAlert.title ||
                     request.content.body != PickupAlert.body)
            }
            guard !Task.isCancelled else { return }
            let obsolete = pending.filter {
                isObsolete($0) || ($0.identifier.hasPrefix(PickupAlert.prefix) && !scheduledIDs.contains($0.identifier))
            }.map(\.identifier)
            if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
            let delivered = await center.deliveredNotifications()
            guard !Task.isCancelled else { return }
            let dismissed = delivered.map(\.request).filter(isObsolete).map(\.identifier)
            if !dismissed.isEmpty { center.removeDeliveredNotifications(withIdentifiers: dismissed) }

            var failed = false
            for entry in plan.upcoming {
                guard !Task.isCancelled else { return }
                let date = entry.date
                guard date > Date() else { continue }
                let id = PickupAlert.prefix + entry.id
                if let existing = pending.first(where: { $0.identifier == id }), !isObsolete(existing),
                   (existing.content.userInfo[PickupAlert.dateKey] as? NSNumber)?.doubleValue == date.timeIntervalSince1970 {
                    continue
                }
                let content = UNMutableNotificationContent()
                content.title = PickupAlert.title
                content.body = PickupAlert.body
                content.sound = .default
                content.userInfo = [PickupAlert.dateKey: date.timeIntervalSince1970]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
                do { try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) }
                catch {
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    failed = true
                }
            }
            if failed && !Task.isCancelled {
                reportFailure("Your session is saved. iOS couldn’t schedule a pickup reminder. Check notifications for Deep in Settings.")
            }
        }
    }

    @discardableResult
    func sync(_ focus: ActiveFocus?, alertsEnabled: Bool, foreground: Bool,
              reportFailure: @escaping @MainActor (String) -> Void) -> Task<Void, Never> {
        #if !DEEP_PERSONAL
        // iOS starts a Live Activity only while Deep is on screen. Ask before
        // the queued work below, so locking the iPhone right away can't miss it.
        let open = focus.flatMap { $0.endDate(at: .now) == nil ? $0 : nil }
        wantedSession = open?.id
        if foreground, let open { requestActivity(for: open, at: .now) }
        #endif
        // Ending the previous activity and adding the new alert are asynchronous.
        // Apply transitions in order, even when Pause and Resume are tapped together.
        let previous = pending
        let work = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let plan = CompletionAlertPlan(focus, enabled: alertsEnabled, now: Date())
            await scheduleCompletion(plan, center: center, reportFailure: reportFailure)
            let now = Date()
            let current = focus.flatMap { $0.endDate(at: now) == nil ? $0 : nil }
            if current != nil || focus == nil {
                center.removeDeliveredNotifications(withIdentifiers: [FocusCompletionAlert.identifier])
            }

            #if !DEEP_PERSONAL
            let activities = Activity<FocusActivity>.activities
            for activity in activities {
                let id = activity.attributes.sessionID
                // Work queued for an earlier session must leave the newest one's activity alone.
                guard activity.attributes.title != nil || (id != current?.id && id != wantedSession) else { continue }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard let current, current.id == wantedSession,
                  let activity = activities.first(where: { $0.attributes.sessionID == current.id && $0.attributes.title == nil })
            else { return }
            await activity.update(Self.content(for: current, at: now))
            #endif
        }
        pending = work
        return work
    }

    #if !DEEP_PERSONAL
    private var wantedSession: String?

    private static func content(for focus: ActiveFocus, at now: Date) -> ActivityContent<FocusActivity.ContentState> {
        var deadline: Date?
        if case let .running(until) = focus.clock { deadline = until }
        let state = FocusActivity.ContentState(deadline: deadline, seconds: Int(ceil(focus.remaining(at: now))),
                                               targetSeconds: focus.targetSeconds)
        return ActivityContent(state: state, staleDate: deadline)
    }

    private func requestActivity(for focus: ActiveFocus, at now: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              !Activity<FocusActivity>.activities.contains(where: {
                  $0.attributes.sessionID == focus.id && $0.attributes.title == nil
              }) else { return }
        do {
            _ = try Activity.request(attributes: FocusActivity(sessionID: focus.id, title: nil),
                                     content: Self.content(for: focus, at: now), pushType: nil)
        } catch {
            Logger(subsystem: "Deep", category: "Live Activity")
                .error("Could not start: \(error.localizedDescription, privacy: .public)")
        }
    }
    #endif
}
