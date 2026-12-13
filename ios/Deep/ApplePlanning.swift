import EventKit
import SwiftUI

struct AppleList: Identifiable {
    let id: String
    let name: String
    let account: String
}

@MainActor
final class ApplePlanning: ObservableObject {
    private let events = EKEventStore()
    @Published private(set) var lists: [AppleList] = []
    @Published private(set) var syncing = false
    @Published private(set) var syncProblem: String?
    @Published var accessProblem: String?
    private var refreshAgain = false

    func hasAccess(_ type: EKEntityType) -> Bool {
        EKEventStore.authorizationStatus(for: type) == .fullAccess
    }

    func requestAccess(_ type: EKEntityType) async -> Bool {
        accessProblem = nil
        if hasAccess(type) { return true }
        do {
            let granted: Bool
            if type == .reminder { granted = try await events.requestFullAccessToReminders() }
            else { granted = try await events.requestFullAccessToEvents() }
            if !granted { accessProblem = "Allow access in iPhone Settings to connect this app." }
            return granted
        } catch {
            accessProblem = error.localizedDescription
            return false
        }
    }

    func loadLists() {
        guard hasAccess(.reminder) else { lists = []; return }
        lists = events.calendars(for: .reminder).filter(\.allowsContentModifications)
            .map { AppleList(id: $0.calendarIdentifier, name: $0.title, account: $0.source.title) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func createList() -> String? {
        guard hasAccess(.reminder) else { return nil }
        guard let source = events.defaultCalendarForNewReminders()?.source
                ?? events.sources.first(where: { $0.sourceType == .local }) else {
            accessProblem = "Add a Reminders account on this iPhone first."
            return nil
        }
        let list = EKCalendar(for: .reminder, eventStore: events)
        list.title = "Deep"
        list.source = source
        do {
            try events.saveCalendar(list, commit: true)
            loadLists()
            return list.calendarIdentifier
        } catch {
            accessProblem = error.localizedDescription
            return nil
        }
    }

    func agenda(on day: Date) -> [AgendaEvent] {
        guard let interval = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: day) else { return [] }
        return agenda(in: interval)
    }

    func focusEvents(at date: Date) -> [AgendaEvent] {
        let calendar = Calendar.autoupdatingCurrent
        guard let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: date)) else { return [] }
        return agenda(in: DateInterval(start: date, end: end))
    }

    private func agenda(in interval: DateInterval) -> [AgendaEvent] {
        guard hasAccess(.event) else { return [] }
        let predicate = events.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return events.events(matching: predicate).filter { $0.status != .canceled && $0.startDate < interval.end && $0.endDate > interval.start }
            .map {
                AgendaEvent(id: "\($0.calendarItemIdentifier)/\($0.startDate.timeIntervalSinceReferenceDate)",
                            title: $0.title ?? "Calendar event", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay,
                            reservesTime: $0.availability != .free && $0.attendees?.contains {
                                $0.isCurrentUser && $0.participantStatus == .declined
                            } != true)
            }
            .sorted { lhs, rhs in
                if lhs.allDay != rhs.allDay { return lhs.allDay }
                return lhs.start < rhs.start
            }
    }

    func refresh(_ store: JournalStore) {
        guard !store.loadFailed, store.journal.reminders?.listID != nil else { syncProblem = nil; return }
        guard !syncing else { refreshAgain = true; return }
        syncing = true
        Task {
            defer { syncing = false }
            repeat {
                refreshAgain = false
                guard let id = store.journal.reminders?.listID else { syncProblem = nil; return }
                guard hasAccess(.reminder) else { syncProblem = "Reminders access is off in Settings."; return }
                guard let list = events.calendar(withIdentifier: id), list.allowsContentModifications else {
                    syncProblem = "This list is unavailable. Choose a writable list to resume syncing."
                    return
                }
                let predicate = events.predicateForReminders(in: [list])
                let fetched: [EKReminder]? = await withCheckedContinuation { continuation in
                    events.fetchReminders(matching: predicate) { continuation.resume(returning: $0) }
                }
                guard !store.loadFailed, store.journal.reminders?.listID == id, hasAccess(.reminder) else { continue }
                if refreshAgain { continue }
                guard let fetched else { syncProblem = "Reminders couldn’t be read. Try syncing again."; return }
                do {
                    try apply(fetched, to: store, list: list)
                    syncProblem = nil
                } catch {
                    events.reset()
                    syncProblem = error.localizedDescription
                    return
                }
            } while refreshAgain
        }
    }

    private func apply(_ reminders: [EKReminder], to store: JournalStore, list: EKCalendar) throws {
        let listID = list.calendarIdentifier
        var items: [String: EKReminder] = [:]
        var records: [ReminderRecord] = []
        for item in reminders where !item.hasRecurrenceRules {
            guard let title = item.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            items[item.calendarItemIdentifier] = item
            let parts = item.dueDateComponents
            let day = parts.flatMap { c -> String? in
                guard let y = c.year, let m = c.month, let d = c.day else { return nil }
                return String(format: "%04d-%02d-%02d", y, m, d)
            }
            let marker = item.url.flatMap(ReminderTaskURL.taskID)
            records.append(ReminderRecord(id: item.calendarItemIdentifier, externalID: item.calendarItemExternalIdentifier ?? "",
                                          originTaskID: marker, fields: ReminderFields(title: title, day: day, done: item.isCompleted)))
        }
        // Never commit a partial or ambiguous EventKit snapshot.
        guard ReminderRecord.hasUniqueIDs(records) else { throw CocoaError(.fileReadCorruptFile) }
        var next = store.journal
        let writes = next.reconcileReminders(records, listID: listID)
        var saved: [(ReminderWrite, EKReminder)] = []
        for write in writes {
            let item: EKReminder
            if let id = write.itemID {
                guard let existing = items[id] else { throw CocoaError(.fileNoSuchFile) }
                item = existing
            } else {
                item = EKReminder(eventStore: events)
                item.calendar = list
                item.url = ReminderTaskURL.make(write.taskID)
            }
            if item.title != write.fields.title { item.title = write.fields.title }
            if let day = write.fields.day {
                var components = item.dueDateComponents ?? DateComponents()
                let parts = day.split(separator: "-").compactMap { Int($0) }
                guard parts.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
                if components.year != parts[0] || components.month != parts[1] || components.day != parts[2] {
                    components.year = parts[0]; components.month = parts[1]; components.day = parts[2]
                    item.dueDateComponents = components
                }
            } else if item.dueDateComponents != nil { item.dueDateComponents = nil }
            if item.isCompleted != write.fields.done { item.isCompleted = write.fields.done }
            try events.save(item, commit: false)
            saved.append((write, item))
        }
        if !saved.isEmpty { try events.commit() }
        for (write, item) in saved {
            next.reminders?.links[listID, default: [:]][write.taskID] = ReminderLink(
                itemID: item.calendarItemIdentifier, externalID: item.calendarItemExternalIdentifier ?? "", previous: write.fields)
        }
        guard store.change({ $0 = next }) else { throw CocoaError(.fileWriteUnknown) }
    }
}
