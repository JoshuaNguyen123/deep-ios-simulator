import ActivityKit
import Foundation
import UserNotifications

enum FocusCompletionAlert {
    static let identifier = "deep.current-focus"
    static let sessionKey = "focusSession"
}

@MainActor
final class SessionSignals {
    private var pending: Task<Void, Never>?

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
            let state = FocusActivity.ContentState(deadline: deadline, seconds: Int(ceil(current.remaining(at: now))))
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
