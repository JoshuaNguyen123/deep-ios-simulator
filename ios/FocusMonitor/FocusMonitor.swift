import DeviceActivity
import OSLog

final class FocusMonitor: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity.rawValue.hasPrefix(FocusShieldStore.activityPrefix) else { return }
        do {
            try FocusShieldStore.lease().release(owner: activity.rawValue) {
                FocusShieldStore.settings.clearAllSettings()
            }
        } catch {
            Logger(subsystem: "Deep", category: "Screen Time").error("Could not release the focus shield at interval end: \(error.localizedDescription, privacy: .private)")
        }
    }
}
