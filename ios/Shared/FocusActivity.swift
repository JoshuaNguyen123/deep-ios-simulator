import ActivityKit
import Foundation

struct FocusActivity: ActivityAttributes {
    let sessionID: String
    let title: String

    struct ContentState: Codable, Hashable {
        var deadline: Date?
        var seconds: Int
    }
}
