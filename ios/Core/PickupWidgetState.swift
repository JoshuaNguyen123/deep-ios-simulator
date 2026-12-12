import Foundation

enum PickupWidgetState: Codable, Equatable {
    static let kind = "DeepPickup"

    case empty
    case ready(entryID: String, title: String, note: String?)
    case running(title: String, until: Date)
    case paused(title: String)
    case review(title: String)

    var url: URL {
        guard case let .ready(entryID, _, _) = self else {
            return URL(string: "deepfocus://focus")!
        }
        var parts = URLComponents()
        parts.scheme = "deepfocus"
        parts.host = "continue"
        parts.queryItems = [URLQueryItem(name: "entry", value: entryID)]
        return parts.url!
    }

    static func entryID(in url: URL) -> String? {
        guard url.scheme?.lowercased() == "deepfocus", url.host?.lowercased() == "continue",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == "entry", let id = items[0].value, !id.isEmpty else { return nil }
        return id
    }
}
