#if !DEEP_PERSONAL
import ActivityKit
#endif
import Foundation
import UserNotifications

enum FocusCompletionAlert {
    static let identifier = "deep.current-focus"
    static let sessionKey = "focusSession"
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
    private var pending: Task<Void, Never>?
    private var pickupWork: Task<Void, Never>?

    func syncPickups(_ entries: [FocusEntry], reportFailure: @escaping @MainActor () -> Void) {
        let previous = pickupWork
        pickupWork = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let ids = Set(entries.map { PickupAlert.prefix + $0.id })
            let pending = await center.pendingNotificationRequests()
            // Remove older personal previews even if a replacement cannot be
            // scheduled. An expired reminder must never be delivered twice.
            func isObsolete(_ request: UNNotificationRequest) -> Bool {
                request.identifier.hasPrefix(PickupAlert.prefix) &&
                    (!ids.contains(request.identifier) || request.content.title != PickupAlert.title ||
                     request.content.body != PickupAlert.body)
            }
            let obsolete = pending.filter(isObsolete).map(\.identifier)
            if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
            let delivered = await center.deliveredNotifications()
            let dismissed = delivered.map(\.request).filter(isObsolete).map(\.identifier)
            if !dismissed.isEmpty { center.removeDeliveredNotifications(withIdentifiers: dismissed) }

            for entry in entries {
                guard let date = entry.pickupAt, date > Date() else { continue }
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
                catch { reportFailure() }
            }
        }
    }

    func sync(_ focus: ActiveFocus?, alertsEnabled: Bool, foreground: Bool) {
        // Ending the previous activity and adding the new alert are asynchronous.
        // Apply transitions in order, even when Pause and Resume are tapped together.
        let previous = pending
        pending = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let alertID = FocusCompletionAlert.identifier
            center.removePendingNotificationRequests(withIdentifiers: [alertID])
            let now = Date()
            let current = focus.flatMap { $0.endDate(at: now) == nil ? $0 : nil }
            if current != nil || focus == nil { center.removeDeliveredNotifications(withIdentifiers: [alertID]) }
            if let current, case let .running(until) = current.clock, alertsEnabled {
                let content = UNMutableNotificationContent()
                content.title = "Focus block complete"
                content.body = "Open Deep to save your session."
                content.sound = .default
                content.userInfo = [FocusCompletionAlert.sessionKey: current.id]
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, until.timeIntervalSinceNow), repeats: false)
                try? await center.add(UNNotificationRequest(identifier: alertID, content: content, trigger: trigger))
            }

            #if !DEEP_PERSONAL
            let activities = Activity<FocusActivity>.activities
            for activity in activities where activity.attributes.sessionID != current?.id || activity.attributes.title != nil {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            guard let current, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let deadline: Date?
            switch current.clock {
            case let .running(until): deadline = until
            default: deadline = nil
            }
            let state = FocusActivity.ContentState(deadline: deadline, seconds: Int(ceil(current.remaining(at: now))),
                                                   targetSeconds: current.targetSeconds)
            let content = ActivityContent(state: state, staleDate: deadline)
            if let activity = activities.first(where: { $0.attributes.sessionID == current.id && $0.attributes.title == nil }) {
                await activity.update(content)
            } else if foreground {
                _ = try? Activity.request(attributes: FocusActivity(sessionID: current.id, title: nil),
                                          content: content, pushType: nil)
            }
            #endif
        }
    }
}
