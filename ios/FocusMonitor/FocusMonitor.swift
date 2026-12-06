import DeviceActivity
import OSLog

final class FocusMonitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        if activity.rawValue.hasPrefix(FocusShieldStore.releaseAtStartPrefix) { release(activity) }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        if activity.rawValue.hasPrefix(FocusShieldStore.activityPrefix) { release(activity) }
    }

    private func release(_ activity: DeviceActivityName) {
        do {
            try FocusShieldStore.lease().release(owner: activity.rawValue) {
                FocusShieldStore.settings.clearAllSettings()
            }
        } catch {
            Logger(subsystem: "Deep", category: "Screen Time").error("Could not release the focus shield at the scheduled boundary: \(error.localizedDescription, privacy: .private)")
        }
    }
}
