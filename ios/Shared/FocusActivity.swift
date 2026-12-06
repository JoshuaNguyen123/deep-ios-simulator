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
    }
}
