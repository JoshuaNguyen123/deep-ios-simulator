import Foundation

enum PickupWidgetState: Codable, Equatable {
    static let kind = "DeepPickup"
    static let timerKind = "DeepTimer"

    case empty
    case ready(entryID: String, title: String, note: String?)
    // Optional fields allow the extension to read snapshots from older builds.
    case running(title: String, until: Date, targetSeconds: Int? = nil)
    case paused(title: String, seconds: Int? = nil, targetSeconds: Int? = nil)
    case review(title: String)

    /// WidgetKit schedules a second entry at the deadline, even if Deep stays suspended.
    func timeline(at now: Date) -> [(Date, Self)] {
        guard case let .running(title, until, _) = self else { return [(now, self)] }
        let review = Self.review(title: title)
        return until > now ? [(now, self), (until, review)] : [(now, review)]
    }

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
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil,
              url.path.isEmpty, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == "entry", let id = items[0].value, !id.isEmpty else { return nil }
        return id
    }
}
