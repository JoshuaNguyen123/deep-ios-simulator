import Foundation

struct AgendaEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let reservesTime: Bool
}

struct FocusGap {
    let event: AgendaEvent
    let minutes: Int

    static func beforeNextEvent(in events: [AgendaEvent], at now: Date, targetMinutes: Int) -> Self? {
        let busy = events.filter { $0.reservesTime && !$0.allDay && $0.end > now && $0.end > $0.start }
        guard !busy.contains(where: { $0.start <= now }),
              let next = busy.min(by: { $0.start < $1.start }) else { return nil }
        let minutes = Int(next.start.timeIntervalSince(now) / 60)
        guard minutes >= 1, minutes < targetMinutes else { return nil }
        return Self(event: next, minutes: minutes)
    }
}

/// A single proposed Calendar event. Only the fields shown in Apple's editor
/// cross the app boundary. The system handles saving and canceling.
struct FocusEventDraft: Identifiable {
    let id = UUID()
    let title: String
    let start: Date
    let end: Date

    init(task: FocusTask, destination: TaskDestination, now: Date, calendar: Calendar = .current) {
        title = task.title
        let nextSlot = Date(timeIntervalSince1970: ceil((now.timeIntervalSince1970 + 60) / 300) * 300)
        if destination == .tomorrow,
           let day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) {
            start = morning
        } else {
            start = nextSlot
        }
        end = start.addingTimeInterval(Double(min(720, max(1, task.minutes))) * 60)
    }
}
