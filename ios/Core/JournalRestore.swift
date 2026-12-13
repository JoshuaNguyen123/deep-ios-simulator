import Foundation

enum RecoveryIssue: LocalizedError {
    case invalid, busy, changed, empty
    var errorDescription: String? {
        switch self {
        case .invalid: return "Choose a full journal JSON exported from Deep for iPhone or a Deep sessions CSV."
        case .busy: return "Finish or discard the current timer and wait for any import to finish."
        case .changed: return "Your journal changed. Choose the file again to review the latest counts."
        case .empty: return "There are no tasks or sessions to restore."
        }
    }
}

/// A validated proposal. No write occurs until the exact preview is confirmed.
struct JournalRecovery {
    let original: Journal
    let result: Journal
    let exportedAt: Date?
    let skipped: Int
    var replaces: Bool { exportedAt != nil }
    var sessionCount: Int { result.sessions.count - (replaces ? 0 : original.sessions.count) }

    func apply(to journal: inout Journal) throws {
        guard journal == original else { throw RecoveryIssue.changed }
        journal = result
    }

    static func valid(_ date: Date) -> Bool {
        date.timeIntervalSince1970.isFinite && date >= .distantPast && date <= .distantFuture
    }

    private struct File: Decodable {
        let format: String
        let version: Int
        let timestampUnit: String
        let exportedAt: Date
        let journal: Journal
    }

    init(_ data: Data, current: Journal) throws {
        guard current.active == nil else { throw RecoveryIssue.busy }
        guard data.count <= DesktopBackupInput.byteLimit else { throw BackupError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) else { throw RecoveryIssue.invalid }
        original = current
        let stripped = text.drop(while: { $0 == "\u{FEFF}" || $0.isWhitespace })
        if stripped.first == "{" {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            guard let file = try? decoder.decode(File.self, from: Data(stripped.utf8)),
                  file.format == "Deep Journal", file.version == 1, file.journal.version == 1,
                  file.timestampUnit == "milliseconds since 1970 UTC", Self.valid(file.exportedAt)
            else { throw RecoveryIssue.invalid }
            var next = file.journal
            guard !next.tasks.isEmpty || !next.sessions.isEmpty else { throw RecoveryIssue.empty }
            guard next.tasks.count + next.sessions.count <= 100_000,
                  Self.isConsistent(next) else { throw RecoveryIssue.invalid }
            if var active = next.active {
                try active.freezeForRestore(at: file.exportedAt)
                next.active = active
            }
            // An imported document cannot grant access to a list or schedule alerts.
            next.calendarEnabled = nil
            next.reminders = nil
            for i in next.sessions.indices { next.sessions[i].pickupAt = nil }
            result = next
            exportedAt = file.exportedAt
            skipped = 0
        } else {
            var next = current
            let entries = try Self.sessionsCSV(stripped)
            guard !entries.isEmpty else { throw RecoveryIssue.empty }
            var seen = Set(current.sessions.filter { Self.valid($0.startedAt) }.map(SessionKey.init))
            let additions = entries.filter { seen.insert(SessionKey($0)).inserted }
            if !additions.isEmpty {
                next.sessions.append(contentsOf: additions)
                next.sessions.sort { $0.startedAt > $1.startedAt }
            }
            result = next
            exportedAt = nil
            skipped = entries.count - additions.count
        }
    }

    // A file can decode successfully yet still be unsafe to display or sync.
    // Local journals have no import count limit. Never freeze a live clock on launch.
    static func isConsistent(_ journal: Journal) -> Bool {
        var taskIDs = Set<String>()
        for task in journal.tasks {
            guard !task.id.isEmpty, taskIDs.insert(task.id).inserted, !task.title.isEmpty,
                  (1...720).contains(task.minutes) else { return false }
        }
        var sessionIDs = Set<String>()
        for entry in journal.sessions {
            guard sessionIDs.insert(entry.id).inserted, validEntry(entry),
                  entry.pickupAt.map(valid) ?? true else { return false }
        }
        if let trial = journal.windowTrial, !(0..<24).contains(trial.hour) || !valid(trial.firstDay) { return false }
        if var active = journal.active {
            guard !active.id.isEmpty, !sessionIDs.contains(active.id),
                  journal.tasks.contains(where: { $0.id == active.taskID && !$0.done })
            else { return false }
            // Validate a copy so the persisted running/paused state stays intact.
            do { try active.freezeForRestore(at: active.startedAt) }
            catch { return false }
        }
        return true
    }

    private static func validEntry(_ e: FocusEntry) -> Bool {
        !e.id.isEmpty && valid(e.startedAt) && valid(e.endedAt) && e.endedAt >= e.startedAt &&
        (0...31_622_400).contains(e.seconds) &&
        (e.targetSeconds.map { (1...31_622_400).contains($0) } ?? true) &&
        (e.localMood.map { (1...10).contains($0) } ?? true) &&
        (e.desktopContext?.mood.map { (1...10).contains($0) } ?? true) &&
        (e.desktopContext?.interruptions.map { (0...1_000_000).contains($0) } ?? true) &&
        (e.offTaskMinutes.map { (0...527_040).contains($0) } ?? true) &&
        (e.importedPauseCount.map { (0...1_000_000).contains($0) } ?? true) &&
        (e.runs?.allSatisfy { valid($0.start) && valid($0.end) && $0.start <= $0.end } ?? true)
    }

    private struct SessionKey: Hashable {
        let firstMillisecond: Int64
        let seconds: Int
        let subject, task: String
        init(_ entry: FocusEntry) {
            firstMillisecond = Int64((entry.startedAt.timeIntervalSince1970 * 1000).rounded())
            seconds = entry.seconds
            subject = entry.insightSubject ?? ""
            task = FocusEntry.taskHeading(for: entry.title).task
        }
    }

    private static func sessionsCSV(_ source: Substring) throws -> [FocusEntry] {
        let header = "Started UTC,Ended UTC,Task,Subject,Seconds,Target seconds,Mood (1-10),Reflection,Next step,Pauses,Interruptions,Off-task minutes"
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func number(_ value: String) throws -> Int? {
            if value.isEmpty { return nil }
            guard let n = Int(value), n >= 0 else { throw RecoveryIssue.invalid }
            return n
        }
        func string(_ value: String) -> String {
            if value.first == "'", let first = value.dropFirst().first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }),
               "=+-@＝＋－＠".contains(first) { return String(value.dropFirst()) }
            return value
        }
        var entries: [FocusEntry] = [], fields: [String] = []
        var field = "", quoted = false, closed = false, foundHeader = false
        func endRow() throws {
            fields.append(field)
            defer { fields.removeAll(keepingCapacity: true); field = ""; closed = false }
            if fields == [""] { return }
            guard fields.count == 12 else { throw RecoveryIssue.invalid }
            if !foundHeader {
                guard fields.joined(separator: ",") == header else { throw RecoveryIssue.invalid }
                foundHeader = true
                return
            }
            guard let start = formatter.date(from: fields[0]), let duration = try number(fields[4]),
                  duration <= 31_622_400, entries.count < 100_000 else { throw RecoveryIssue.invalid }
            let finish = fields[1].isEmpty ? start.addingTimeInterval(Double(duration)) : formatter.date(from: fields[1])
            guard let finish else { throw RecoveryIssue.invalid }
            let task = string(fields[2]), subject = string(fields[3])
            let interruptions = try number(fields[10])
            let entry = FocusEntry(id: UUID().uuidString, taskID: nil,
                title: subject.isEmpty ? task : subject + " — " + task,
                startedAt: start, endedAt: finish, seconds: duration,
                note: fields[8].isEmpty ? nil : string(fields[8]), targetSeconds: try number(fields[5]),
                subject: subject.isEmpty ? nil : subject,
                desktopContext: interruptions.map { DesktopSessionContext(interruptions: $0) },
                localMood: try number(fields[6]), reflection: fields[7].isEmpty ? nil : string(fields[7]),
                offTaskMinutes: try number(fields[11]), importedPauseCount: try number(fields[9]))
            guard validEntry(entry) else { throw RecoveryIssue.invalid }
            entries.append(entry)
        }
        var index = source.startIndex
        while index < source.endIndex {
            let c = source[index]
            source.formIndex(after: &index)
            if quoted {
                if c != "\"" { field.append(c) }
                else if index < source.endIndex && source[index] == "\"" {
                    field.append(c)
                    source.formIndex(after: &index)
                } else { quoted = false; closed = true }
            } else if c == "," {
                guard fields.count < 11 else { throw RecoveryIssue.invalid }
                fields.append(field); field = ""; closed = false
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                try endRow()
            } else if c == "\"" && field.isEmpty && !closed {
                quoted = true
            } else {
                guard !closed && c != "\"" else { throw RecoveryIssue.invalid }
                field.append(c)
            }
        }
        guard !quoted else { throw RecoveryIssue.invalid }
        if !field.isEmpty || !fields.isEmpty || closed { try endRow() }
        guard foundHeader else { throw RecoveryIssue.invalid }
        return entries
    }
}

#if canImport(CryptoKit) && canImport(CommonCrypto)
import CryptoKit
import CommonCrypto

/// Version 1 fixes the KDF cost and AES-GCM parameters. Never trust a file
/// to choose an iteration count or supply executable restore instructions.
struct LockedJournal: Codable, Sendable {
    private let format: String
    private let salt: Data
    private let sealed: Data
    private static let marker = "Deep Encrypted Journal v1"
    enum Issue: LocalizedError {
        case invalid, password, verification
        var errorDescription: String? {
            switch self {
            case .invalid: return "The password is incorrect or the backup is damaged."
            case .password: return "Use at least 12 characters and no more than 1,024 bytes."
            case .verification: return "Deep could not verify this backup. Keep your original journal."
            }
        }
    }

    static func recognize(_ data: Data) -> Self? {
        guard data.count <= DesktopBackupInput.byteLimit,
              let box = try? JSONDecoder().decode(Self.self, from: data),
              box.format == marker else { return nil }
        return box
    }

    private func key(_ password: String) throws -> SymmetricKey {
        let bytes = password.precomposedStringWithCanonicalMapping.utf8CString
        guard salt.count == 16, bytes.count > 1, bytes.count <= 1025 else { throw Issue.invalid }
        var output = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeBufferPointer { phrase in
            salt.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), phrase.baseAddress!, phrase.count - 1,
                    buffer.bindMemory(to: UInt8.self).baseAddress!, buffer.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &output, 32)
            }
        }
        guard status == kCCSuccess else { throw Issue.verification }
        return SymmetricKey(data: output)
    }

    func unlock(_ password: String) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key(password),
                                    authenticating: Data(Self.marker.utf8))
        } catch { throw Issue.invalid }
    }

    static func backup(_ journal: Journal, password: String, at date: Date) throws -> Data {
        guard password.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12,
              password.precomposedStringWithCanonicalMapping.utf8.count <= 1024 else { throw Issue.password }
        let plain = try JournalExportFormat.journal.data(from: journal, at: date)
        guard plain.count <= DesktopBackupInput.byteLimit else { throw BackupError.tooLarge }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = try Self(format: marker, salt: salt, sealed: Data()).key(password)
        guard let sealed = try AES.GCM.seal(plain, using: key, authenticating: Data(marker.utf8)).combined
        else { throw Issue.verification }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let bytes = try encoder.encode(Self(format: marker, salt: salt, sealed: sealed))
        guard bytes.count <= DesktopBackupInput.byteLimit else { throw BackupError.tooLarge }
        guard let box = recognize(bytes), try box.unlock(password) == plain,
              try JournalRecovery(plain, current: Journal()).replaces else { throw Issue.verification }
        return bytes
    }
}
#endif
