import Foundation

/// Device Activity reports cumulative thresholds once per registration. Keep only
/// the largest confirmed threshold, never a list of apps or individual visits.
struct OffTaskLedger {
    static let prefix = "deep.offtask."
    let directory: URL

    struct Reading: Codable, Equatable {
        let sessionID: String
        var carriedMinutes: Int
        var segment: Segment?

        struct Segment: Codable, Equatable {
            let owner: String
            let selectionID: String
            let start: Date
            let deadline: Date
            var minutes = 0
        }

        var minutes: Int { carriedMinutes + (segment?.minutes ?? 0) }

        mutating func close() {
            carriedMinutes = minutes
            segment = nil
        }
    }

    // Bound the number of Screen Time events even for a twelve-hour timer.
    // Keep the first few minutes precise and spread the remaining milestones.
    static func thresholds(seconds: TimeInterval) -> [Int] {
        guard seconds >= 60 else { return [] }
        let minutes = Int(min(seconds, 12 * 3600)) / 60
        if minutes <= 20 { return Array(1...minutes) }
        let step = Int(ceil(Double(minutes - 8) / 12))
        return Array(1...8) + Array(stride(from: 8 + step, to: minutes, by: step)) + [minutes]
    }

    private var file: URL { directory.appendingPathComponent("focus-off-task.json") }

    private func read() throws -> Reading? {
        do { return try JSONDecoder().decode(Reading.self, from: Data(contentsOf: file)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private func update(_ edit: (inout Reading?) -> Void) throws -> Reading? {
        var result: Reading?
        try FocusShieldLease(directory: directory).withLock { _ in
            let original = try read()
            result = original
            edit(&result)
            guard result != original else { return }
            if let result {
                try JSONEncoder().encode(result).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } else {
                try FileManager.default.removeItem(at: file)
            }
        }
        return result
    }

    func snapshot() throws -> Reading? { try update { _ in } }

    func start(sessionID: String, segment: Reading.Segment) throws {
        _ = try update { current in
            let carry = current?.sessionID == sessionID ? current?.minutes ?? 0 : 0
            current = Reading(sessionID: sessionID, carriedMinutes: carry, segment: segment)
        }
    }

    @discardableResult
    func stop(keeping sessionID: String?) throws -> Reading? {
        try update { current in
            if current?.sessionID == sessionID { current?.close() } else { current = nil }
        }
    }

    func record(owner: String, event: String, at now: Date) throws {
        guard owner.hasPrefix(Self.prefix), let minutes = Int(event), minutes > 0 else { return }
        _ = try update { current in
            guard let segment = current?.segment, segment.owner == owner,
                  minutes > segment.minutes, now <= segment.deadline,
                  now.timeIntervalSince(segment.start) + 1 >= Double(minutes) * 60,
                  Self.thresholds(seconds: segment.deadline.timeIntervalSince(segment.start)).contains(minutes)
            else { return }
            current?.segment?.minutes = minutes
        }
    }
}
