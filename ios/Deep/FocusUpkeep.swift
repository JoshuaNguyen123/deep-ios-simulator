#if !DEEP_NO_SCREEN_TIME
import FamilyControls
#endif
import Foundation

/// Keeps app blocking, the completion alert and the Live Activity in step with
/// the journal, whether a screen, Siri or a Lock Screen button changed it.
@MainActor
enum FocusUpkeep {
    static func connectIntents() {
        FocusCommands.handler = { try await perform($0, session: $1) }
    }

    @discardableResult
    static func reconcile(foreground: Bool) -> Task<Void, Never>? {
        #if !DEEP_NO_SCREEN_TIME
        syncBlocking()
        #endif
        return syncSignals(foreground: foreground)
    }

    private static func syncSignals(foreground: Bool) -> Task<Void, Never>? {
        let store = JournalStore.shared
        guard !store.loadFailed else { return nil }
        let alerts = UserDefaults.standard.bool(forKey: FocusCompletionAlert.enabledKey)
        return SessionSignals.shared.sync(store.journal.active, alertsEnabled: alerts, foreground: foreground) { id in
            let enabled = UserDefaults.standard.bool(forKey: FocusCompletionAlert.enabledKey)
            guard CompletionAlertPlan(store.journal.active, enabled: enabled, now: .now)?.sessionID == id else { return }
            store.message = "The timer is running, but Deep couldn’t schedule its alert. Check Notifications in Today → Alerts, Calendar and Reminders."
        }
    }

    #if !DEEP_NO_SCREEN_TIME
    static func syncBlocking() {
        let store = JournalStore.shared
        let blocking = AppBlocking.shared
        let status = AuthorizationCenter.shared.authorizationStatus
        let focus = store.loadFailed ? nil : store.journal.active
        if status == .denied { blocking.forgetRevokedSelection() }
        guard !blocking.refreshAccessIfNeeded(for: focus, status: status, then: syncBlocking) else { return }
        blocking.sync(focus, authorized: status == .approved)
    }
    #endif

    private static func perform(_ command: FocusCommand, session: String?) async throws -> String {
        let store = JournalStore.shared
        // iOS may have started Deep while the iPhone was still locked.
        if store.loadFailed && store.damagedFile == nil { store.reload() }
        guard !store.loadFailed else { throw FocusCommandIssue.unavailable }

        var next = store.journal
        let reply = try next.perform(command, session: session, at: .now)
        guard store.change({ $0 = next }) else { throw FocusCommandIssue.unavailable }
        switch command {
        case .start, .finish: store.sessionRequested = true
        case .pause, .resume, .extend: break
        }

        #if !DEEP_NO_SCREEN_TIME
        // A process started in the background can't ask about Screen Time access.
        // It leaves a running block's monitor alone until Deep is next opened.
        if AuthorizationCenter.shared.authorizationStatus != .notDetermined ||
            FocusShieldWindow(store.journal.active, at: .now) == nil {
            syncBlocking()
        }
        #endif
        // iOS can suspend Deep as soon as this returns, so don't leave the
        // automatic backup waiting for more changes.
        store.backups.flush()
        await syncSignals(foreground: false)?.value
        return reply
    }
}
