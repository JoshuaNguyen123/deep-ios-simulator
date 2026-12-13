import Foundation

enum ReminderTaskURL {
    static func make(_ id: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "deepfocus"
        parts.host = "task"
        parts.queryItems = [URLQueryItem(name: "id", value: id)]
        return parts.url
    }

    static func taskID(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "deepfocus", url.host?.lowercased() == "task",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty else { return nil }
        return id
    }
}

struct ReminderFields: Codable, Equatable {
    var title: String
    var day: String?
    var done: Bool

    init(title: String, day: String?, done: Bool) {
        self.title = title
        self.day = day
        self.done = done
    }

    init(_ task: FocusTask) {
        self.init(title: task.title, day: task.day, done: task.done)
    }

    // Edits to different fields combine. Reminders wins simultaneous edits to the same field.
    func merged(local: Self, remote: Self) -> Self {
        Self(title: remote.title == title ? local.title : remote.title,
             day: remote.day == day ? local.day : remote.day,
             done: remote.done == done ? local.done : remote.done)
    }
}

struct ReminderRecord {
    static func hasUniqueIDs(_ records: [Self]) -> Bool {
        var ids = Set<String>()
        return records.allSatisfy { !$0.id.isEmpty && ids.insert($0.id).inserted }
    }

    var id: String
    var externalID: String
    var originTaskID: String?
    var fields: ReminderFields
}

struct ReminderLink: Codable, Equatable {
    var itemID: String
    var externalID: String
    var previous: ReminderFields
}

struct ReminderSettings: Codable, Equatable {
    var listID: String?
    var links: [String: [String: ReminderLink]] = [:]
    // Device-only tombstones keep external reminders intact without importing
    // the deleted task again. Never retain the removed title or notes here.
    var ignored: [String: Set<String>]?

    mutating func detachRemovedTask(_ taskID: String) {
        var hidden = ignored ?? [:]
        for list in Array(links.keys) {
            guard let old = links[list]?.removeValue(forKey: taskID) else { continue }
            hidden[list, default: []].insert("id:" + old.itemID)
            if !old.externalID.isEmpty { hidden[list, default: []].insert("external:" + old.externalID) }
        }
        if let listID { hidden[listID, default: []].insert("origin:" + taskID) }
        if !hidden.isEmpty { ignored = hidden }
    }
}

struct ReminderWrite {
    var taskID: String
    var itemID: String?
    var fields: ReminderFields
}

extension Journal {
    /// Called after a complete, successful read of one writable list. Apply to a draft;
    /// publish that draft to the journal only after EventKit commits its batch.
    mutating func reconcileReminders(_ records: [ReminderRecord], listID: String) -> [ReminderWrite] {
        guard var settings = reminders, settings.listID == listID, ReminderRecord.hasUniqueIDs(records) else { return [] }
        var links = settings.links[listID] ?? [:]
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        let byExternal = Dictionary(grouping: records, by: \.externalID)
        let byOrigin = Dictionary(grouping: records, by: \.originTaskID)
        let linkedIDs = Set(links.values.map(\.itemID))
        var claimed = Set<String>()
        var writes: [ReminderWrite] = []

        for index in tasks.indices {
            let task = tasks[index]
            let link = links[task.id]
            let direct = link.flatMap { byID[$0.itemID] }
            let external = link.flatMap { $0.externalID.isEmpty ? nil : byExternal[$0.externalID] }
            let recovered = byOrigin[task.id]?.first { !linkedIDs.contains($0.id) && !claimed.contains($0.id) }
            let unique = external?.count == 1 ? external?.first : nil
            let remote = direct ?? unique.flatMap { linkedIDs.contains($0.id) ? nil : $0 } ?? recovered
            guard let remote, claimed.insert(remote.id).inserted else {
                // A removed or moved reminder stays detached. Keep its Deep task and its history.
                if link == nil && !task.done && active?.taskID != task.id {
                    writes.append(ReminderWrite(taskID: task.id, itemID: nil, fields: ReminderFields(task)))
                }
                continue
            }
            guard active?.taskID != task.id else { continue }
            let local = ReminderFields(task)
            let merged = link?.previous.merged(local: local, remote: remote.fields) ?? local
            tasks[index].title = merged.title
            tasks[index].day = merged.day
            tasks[index].done = merged.done
            if merged.done && !task.done { clearPickupReminders(for: task.id) }
            links[task.id] = ReminderLink(itemID: remote.id, externalID: remote.externalID, previous: merged)
            if remote.fields != merged {
                writes.append(ReminderWrite(taskID: task.id, itemID: remote.id, fields: merged))
            }
        }
        let ignored = settings.ignored?[listID] ?? []
        var occupied = Set(tasks.map(\.id))
        for remote in records where !claimed.contains(remote.id) && !remote.fields.done {
            if ignored.contains("id:" + remote.id) ||
               (byExternal[remote.externalID]?.count == 1 && ignored.contains("external:" + remote.externalID)) ||
               remote.originTaskID.map({ ignored.contains("origin:" + $0) }) == true { continue }
            let id = remote.originTaskID.flatMap { occupied.contains($0) ? nil : $0 } ?? UUID().uuidString
            occupied.insert(id)
            tasks.append(FocusTask(id: id, title: remote.fields.title, day: remote.fields.day,
                                   minutes: 25, steps: [], done: false))
            links[id] = ReminderLink(itemID: remote.id, externalID: remote.externalID, previous: remote.fields)
        }
        settings.links[listID] = links
        reminders = settings
        return writes
    }
}
