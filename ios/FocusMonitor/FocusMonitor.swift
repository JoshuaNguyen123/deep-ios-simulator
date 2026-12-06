import DeviceActivity
import Foundation

final class FocusMonitor: DeviceActivityMonitor {
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity.rawValue.hasPrefix(FocusShieldStore.activityPrefix) else { return }
        try? FocusShieldStore.withOwner { url in
            guard try String(contentsOf: url, encoding: .utf8) == activity.rawValue else { return }
            FocusShieldStore.settings.clearAllSettings()
            try FileManager.default.removeItem(at: url)
        }
    }
}
