import Foundation

/// A queued import. Read once, off the main thread.
struct DesktopBackupInput: Sendable {
    static let byteLimit = 32 * 1024 * 1024
    let name: String
    let read: @Sendable () throws -> Data

    // A provider can change the file after reporting its size. Bound the actual
    // read too, including short reads, with one extra byte to detect overflow.
    static func readLimited(_ file: FileHandle) throws -> Data {
        var data = Data()
        while let chunk = try file.read(upToCount: min(256 * 1024, byteLimit - data.count + 1)),
              !chunk.isEmpty {
            guard chunk.count <= byteLimit - data.count else { throw BackupError.tooLarge }
            data.append(chunk)
        }
        return data
    }

    // Files owns the lifetime of picker copies. Open every file in the delegate
    // callback so even the last selection survives removal of its temporary path.
    static func pickedCopy(_ url: URL) -> Self {
        let opened = Result { try FileHandle(forReadingFrom: url) }
        return Self(name: url.lastPathComponent) {
            let file = try opened.get()
            defer { try? file.close() }
            guard try file.seekToEnd() <= UInt64(byteLimit) else { throw BackupError.tooLarge }
            try file.seek(toOffset: 0)
            return try readLimited(file)
        }
    }
}

private struct DesktopBackup: Decodable {
    let version: Int
    let dailyItems: [Item]
    let later: [Item]?
    let sessions: [Session]

    struct Item: Decodable {
        let id: String
        let title: String
        let day: String?
        let targetMinutes: Int?
        let sortOrder: Int?
        let done: Bool?
        let steps: [TaskStep]?
        let note: String?
        let link: String?
        let dueDay: String?
        let routineId: OptionalString?
    }

    struct Session: Decodable {
        let id: String
        let itemId: String?
        let task: String
        let startedAt: Double
        let endedAt: Double?
        let durationSeconds: Int
        let notes: String?
        let targetSeconds: Int?
        let subject: String?
        let sessionType: String?
        let completed: Bool?
        let mood: OptionalInteger?
        let interruptions: OptionalInteger?
    }

    struct OptionalString: Decodable {
        let value: String?
        init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(String.self) }
    }

    struct OptionalInteger: Decodable {
        let value: Int?
        init(from decoder: Decoder) throws {
            // Earlier imports ignored these optional fields, including malformed values.
            value = try? decoder.singleValueContainer().decode(Int.self)
        }
    }
}

private extension FocusEntry {
    mutating func fillMetadata(from source: DesktopBackup.Session) {
        if targetSeconds == nil, let target = source.targetSeconds, (1...31_622_400).contains(target) { targetSeconds = target }
        if subject == nil, let name = source.subject?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            subject = name
        }
        var context = desktopContext ?? DesktopSessionContext()
        if context.mood == nil, let value = source.mood?.value, (1...10).contains(value) { context.mood = value }
        if context.interruptions == nil, let value = source.interruptions?.value, (0...1_000_000).contains(value) { context.interruptions = value }
        if context.mood != nil || context.interruptions != nil { desktopContext = context }
    }
}

enum BackupError: LocalizedError {
    case unsupported, invalidRecord, tooLarge, phoneJournal

    var errorDescription: String? {
        switch self {
        case .phoneJournal: return "This is an iPhone journal. In History, open Data & privacy, choose Restore from file, then select the journal to review it."
        case .unsupported: return "Choose a Deep JSON backup with version 1, 2, or 3."
        case .invalidRecord: return "The backup contains an invalid task or session."
        case .tooLarge: return "This backup exceeds the 32 MB import limit."
        }
    }
}

struct DesktopImportResult {
    fileprivate var addedTaskIDs: Set<String> = []
    fileprivate var addedSessionIDs: Set<String> = []
    fileprivate var updatedTaskIDs: Set<String> = []
    fileprivate var updatedSessionIDs: Set<String> = []
    var tasks: Int { addedTaskIDs.count }
    var sessions: Int { addedSessionIDs.count }
    var updatedTasks: Int { updatedTaskIDs.count }
    var updatedSessions: Int { updatedSessionIDs.count }
    var hasChanges: Bool { tasks > 0 || sessions > 0 || updatedSessions > 0 || updatedTasks > 0 }

    mutating func include(_ other: Self) {
        addedTaskIDs.formUnion(other.addedTaskIDs)
        addedSessionIDs.formUnion(other.addedSessionIDs)
        updatedTaskIDs.formUnion(other.updatedTaskIDs)
        updatedSessionIDs.formUnion(other.updatedSessionIDs)
        updatedTaskIDs.subtract(addedTaskIDs)
        updatedSessionIDs.subtract(addedSessionIDs)
    }

    var message: String {
        var added: [String] = []
        func count(_ value: Int) -> String { NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal) }
        if tasks > 0 { added.append(tasks == 1 ? "1 task" : "\(count(tasks)) tasks") }
        if sessions > 0 { added.append(sessions == 1 ? "1 focus session" : "\(count(sessions)) focus sessions") }
        var changes: [String] = []
        if !added.isEmpty { changes.append("Added " + added.joined(separator: " and ") + ".") }
        if updatedTasks > 0 {
            let saved = updatedTasks == 1 ? "1 saved task" : "\(count(updatedTasks)) saved tasks"
            changes.append("Updated desktop details for \(saved).")
        }
        if updatedSessions > 0 {
            let saved = updatedSessions == 1 ? "1 saved session" : "\(count(updatedSessions)) saved sessions"
            changes.append("Updated desktop details for \(saved).")
        }
        return changes.isEmpty ? "Your journal is up to date with this backup." : changes.joined(separator: " ")
    }
}

extension Journal {
    func preparingDesktopImport(_ data: Data) throws -> (journal: Journal, result: DesktopImportResult, encoded: Data?) {
        var next = self
        let result = try next.importDesktop(data)
        let encoded = result.hasChanges ? try JSONEncoder().encode(next) : nil
        return (next, result, encoded)
    }

    // Merge the two collections used by the iPhone app. Preserve local edits and
    // the running timer on a repeat import. Nothing is applied until decoding
    // and validating the entire import succeeds.
    mutating func importDesktop(_ data: Data) throws -> DesktopImportResult {
        guard data.count <= DesktopBackupInput.byteLimit else { throw BackupError.tooLarge }
        let backup: DesktopBackup
        do {
            backup = try JSONDecoder().decode(DesktopBackup.self, from: data)
        } catch {
            struct Header: Decodable { let format: String }
            if let format = try? JSONDecoder().decode(Header.self, from: data).format,
               format == "Deep Journal" || format.hasPrefix("Deep Encrypted Journal") {
                throw BackupError.phoneJournal
            }
            throw error
        }
        guard (1...3).contains(backup.version) else { throw BackupError.unsupported }
        let existingTasks = Dictionary(tasks.indices.map { (tasks[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        var taskIDs = Set(existingTasks.keys)
        var routineIDs: [Int: String] = [:]
        let existing = Dictionary(sessions.indices.map { (sessions[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        var sessionIDs = Set(existing.keys)
        var metadata: [(Int, DesktopBackup.Session)] = []
        if let active { sessionIDs.insert(active.id) }
        var incomingTasks: [FocusTask] = []
        var incomingSessions: [FocusEntry] = []
        func appendItem(_ item: DesktopBackup.Item, day: String?) throws {
            guard !item.id.isEmpty, !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw BackupError.invalidRecord
            }
            let routineID = item.routineId?.value.flatMap { $0.isEmpty ? nil : $0 }
            guard taskIDs.insert(item.id).inserted else {
                if let index = existingTasks[item.id], tasks[index].routineID == nil, let routineID {
                    if routineIDs[index] == nil { routineIDs[index] = routineID }
                }
                return
            }
            incomingTasks.append(FocusTask(id: item.id, title: item.title, day: day,
                                           minutes: min(720, max(1, item.targetMinutes ?? 45)),
                                           steps: item.steps ?? [], done: day == nil ? false : (item.done ?? false),
                                           note: item.note, link: item.link, dueDay: item.dueDay, routineID: routineID))
        }
        for item in backup.dailyItems.sorted(by: { ($0.day ?? "", $0.sortOrder ?? 0) < ($1.day ?? "", $1.sortOrder ?? 0) }) {
            guard let day = item.day, day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
                throw BackupError.invalidRecord
            }
            try appendItem(item, day: day)
        }
        for item in (backup.later ?? []).sorted(by: { ($0.sortOrder ?? 0) < ($1.sortOrder ?? 0) }) {
            try appendItem(item, day: nil)
        }
        for session in backup.sessions where session.sessionType != "break" && session.completed != false {
            guard !session.id.isEmpty, session.durationSeconds >= 0, session.durationSeconds <= 86_400 * 366 else {
                throw BackupError.invalidRecord
            }
            if let index = existing[session.id] {
                metadata.append((index, session))
                continue
            }
            guard sessionIDs.insert(session.id).inserted else { continue }
            let start = Date(timeIntervalSince1970: session.startedAt / 1000)
            let end = session.endedAt.map { Date(timeIntervalSince1970: $0 / 1000) }
                ?? start.addingTimeInterval(Double(session.durationSeconds))
            guard JournalRecovery.valid(start), JournalRecovery.valid(end), end >= start else {
                throw BackupError.invalidRecord
            }
            let note = session.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
            var entry = FocusEntry(id: session.id, taskID: session.itemId, title: session.task,
                                   startedAt: start, endedAt: end, seconds: session.durationSeconds,
                                   note: note?.isEmpty == false ? note : nil)
            entry.fillMetadata(from: session)
            incomingSessions.append(entry)
        }
        var updated = Set<Int>()
        for (index, source) in metadata {
            let before = sessions[index]
            sessions[index].fillMetadata(from: source)
            if before != sessions[index] { updated.insert(index) }
        }
        for (index, id) in routineIDs { tasks[index].routineID = id }
        tasks.append(contentsOf: incomingTasks)
        sessions.append(contentsOf: incomingSessions)
        return DesktopImportResult(addedTaskIDs: Set(incomingTasks.map(\.id)),
                                   addedSessionIDs: Set(incomingSessions.map(\.id)),
                                   updatedTaskIDs: Set(routineIDs.keys.map { tasks[$0].id }),
                                   updatedSessionIDs: Set(updated.map { sessions[$0].id }))
    }
}
