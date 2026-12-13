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

/// The Lock Screen needs the clock after first unlock. A name and the ID
/// used to resume work are only available when protected files can be read.
struct WidgetSnapshotStore {
    let directory: URL
    private var clockURL: URL { directory.appendingPathComponent("pickup-widget.json") }
    private var detailsURL: URL { directory.appendingPathComponent("pickup-details.json") }

    private struct Clock: Codable {
        // A required generation rejects legacy snapshots containing plaintext.
        let generation: UUID
        let state: PickupWidgetState
        let hasDetails: Bool
    }

    private struct Details: Codable {
        let generation: UUID
        let state: PickupWidgetState
    }

    struct Reading {
        let state: PickupWidgetState
        let awaitingUnlock: Bool
    }

    private func loadClock() -> Clock? {
        guard let data = try? Data(contentsOf: clockURL),
              let clock = try? JSONDecoder().decode(Clock.self, from: data),
              clock.state == clock.state.clockOnly else { return nil }
        return clock
    }

    func read(includeDetails: Bool = true) -> Reading? {
        guard let clock = loadClock() else { return nil }
        guard includeDetails, clock.hasDetails else {
            return Reading(state: clock.state, awaitingUnlock: false)
        }
        // A writer may be between atomic replacements. Never mix generations.
        guard let data = try? Data(contentsOf: detailsURL),
              let details = try? JSONDecoder().decode(Details.self, from: data),
              details.generation == clock.generation, details.state.clockOnly == clock.state else {
            return Reading(state: clock.state, awaitingUnlock: true)
        }
        return Reading(state: details.state.withoutNote, awaitingUnlock: false)
    }

    @discardableResult
    func writeIfChanged(_ proposed: PickupWidgetState) throws -> Bool {
        let state = proposed.withoutNote
        let hasDetails = state != state.clockOnly
        if let current = read(), !current.awaitingUnlock, current.state == state {
            if !hasDetails { try removeDetails() }
            return false
        }
        let generation = UUID()
        let clock = Clock(generation: generation, state: state.clockOnly, hasDetails: hasDetails)
        let encoder = JSONEncoder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Invalidate the previous private snapshot before publishing another.
        try removeDetails()
        try write(encoder.encode(clock), to: clockURL, protection: .completeFileProtectionUntilFirstUserAuthentication)
        if hasDetails {
            let details = Details(generation: generation, state: state)
            try write(encoder.encode(details), to: detailsURL, protection: .completeFileProtection)
        }
        return true
    }

    private func removeDetails() throws {
        do { try FileManager.default.removeItem(at: detailsURL) }
        catch CocoaError.fileNoSuchFile { }
    }

    private func write(_ data: Data, to url: URL, protection: Data.WritingOptions) throws {
        try data.write(to: url, options: [.atomic, protection])
        #if os(iOS)
        var file = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        do { try file.setResourceValues(policy) }
        catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        #endif
    }
}

private extension PickupWidgetState {
    var withoutNote: Self {
        if case let .ready(id, title, _) = self { return .ready(entryID: id, title: title, note: nil) }
        return self
    }

    var clockOnly: Self {
        switch self {
        case .empty, .ready: return .empty
        case let .running(_, until, target): return .running(title: "", until: until, targetSeconds: target)
        case let .paused(_, seconds, target): return .paused(title: "", seconds: seconds, targetSeconds: target)
        case .review: return .review(title: "")
        }
    }
}
