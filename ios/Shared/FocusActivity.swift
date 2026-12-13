import ActivityKit
import Foundation

struct FocusActivity: ActivityAttributes {
    // The route only navigates. A stale Live Activity may safely open the
    // current session or Today without changing the clock or the journal.
    static let openFocus = URL(string: "deepfocus://focus")!

    let sessionID: String
    let title: String

    struct ContentState: Codable, Hashable {
        var deadline: Date?
        var seconds: Int
        var targetSeconds: Int? = nil
    }
}

enum PickupWidgetFile {
    private static var url: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "DeepAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("pickup-widget.json")
    }

    static func read() -> PickupWidgetState? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PickupWidgetState.self, from: data)
    }

    @discardableResult
    static func writeIfChanged(_ state: PickupWidgetState) throws -> Bool {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        guard read() != state else { return false }
        try JSONEncoder().encode(state).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return true
    }
}
