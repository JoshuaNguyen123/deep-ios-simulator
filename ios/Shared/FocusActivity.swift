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
    // Reject the old unwrapped format before the user first launches the update.
    // It held both task titles and pickup notes without a visibility preference.
    private struct Snapshot: Codable {
        let state: PickupWidgetState
    }

    private static var url: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DeepAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("pickup-widget.json")
    }

    static func read() -> PickupWidgetState? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data).state
    }

    @discardableResult
    static func writeIfChanged(_ state: PickupWidgetState) throws -> Bool {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        guard read() != state else { return false }
        let data = try JSONEncoder().encode(Snapshot(state: state))
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var snapshotURL = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try? snapshotURL.setResourceValues(policy)
        return true
    }
}
