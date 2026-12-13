import ActivityKit
import Foundation

struct FocusActivity: ActivityAttributes {
    // The route only navigates. A stale Live Activity may safely open the
    // current session or Today without changing the clock or the journal.
    static let openFocus = URL(string: "deepfocus://focus")!

    let sessionID: String
    // Only old activities carry a title. Retire those on the next reconciliation.
    let title: String?

    struct ContentState: Codable, Hashable {
        var deadline: Date?
        var seconds: Int
        var targetSeconds: Int? = nil
    }
}

enum PickupWidgetFile {
    static var store: WidgetSnapshotStore? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DeepAppGroup") as? String,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return WidgetSnapshotStore(directory: directory)
    }
}
