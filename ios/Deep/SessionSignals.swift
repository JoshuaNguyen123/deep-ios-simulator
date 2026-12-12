import ActivityKit
import Foundation
import UserNotifications

enum FocusCompletionAlert {
    static let identifier = "deep.current-focus"
    static let sessionKey = "focusSession"
}

enum PickupAlert {
    static let prefix = "deep.pickup."
    static let dateKey = "pickupDate"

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
            let obsolete = pending.map(\.identifier).filter { $0.hasPrefix(PickupAlert.prefix) && !ids.contains($0) }
            if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
            let delivered = await center.deliveredNotifications()
            let dismissed = delivered.map { $0.request.identifier }.filter { $0.hasPrefix(PickupAlert.prefix) && !ids.contains($0) }
            if !dismissed.isEmpty { center.removeDeliveredNotifications(withIdentifiers: dismissed) }

            for entry in entries {
                guard let date = entry.pickupAt, date > Date() else { continue }
                let id = PickupAlert.prefix + entry.id
                let body = entry.note ?? "Open Deep to continue this task."
                if let existing = pending.first(where: { $0.identifier == id }),
                   existing.content.title == entry.title, existing.content.body == body,
                   (existing.content.userInfo[PickupAlert.dateKey] as? NSNumber)?.doubleValue == date.timeIntervalSince1970 {
                    continue
                }
                let content = UNMutableNotificationContent()
                content.title = entry.title
                content.body = body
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

            let activities = Activity<FocusActivity>.activities
            for activity in activities where activity.attributes.sessionID != current?.id {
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
            if let activity = activities.first(where: { $0.attributes.sessionID == current.id }) {
                await activity.update(content)
            } else if foreground {
                _ = try? Activity.request(attributes: FocusActivity(sessionID: current.id, title: current.title),
                                          content: content, pushType: nil)
            }
        }
    }
}
