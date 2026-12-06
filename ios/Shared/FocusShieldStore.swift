import Darwin
import Foundation
import ManagedSettings

/// The monitor and the app share one store. A late callback from a previous
/// block must never remove the shields belonging to a newer block.
enum FocusShieldStore {
    static let activityPrefix = "deep.focus."
    static let settings = ManagedSettingsStore(named: .init("deep.focus"))

    static func withOwner(_ action: (URL) throws -> Void) throws {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DeepAppGroup") as? String,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { throw CocoaError(.fileNoSuchFile) }
        let lock = open(directory.appendingPathComponent("focus-shield.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw POSIXError(.EACCES) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw POSIXError(.EIO) }
        defer { flock(lock, LOCK_UN) }
        try action(directory.appendingPathComponent("focus-shield-owner"))
    }
}
