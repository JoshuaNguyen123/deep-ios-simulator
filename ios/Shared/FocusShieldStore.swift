import Foundation
import ManagedSettings

enum FocusShieldStore {
    static let activityPrefix = "deep.focus."
    static let releaseAtStartPrefix = activityPrefix + "release."
    static let settings = ManagedSettingsStore(named: .init("deep.focus"))

    static func ledger() throws -> OffTaskLedger {
        OffTaskLedger(directory: try lease().directory)
    }

    static func lease() throws -> FocusShieldLease {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DeepAppGroup") as? String,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return FocusShieldLease(directory: directory)
    }
}
