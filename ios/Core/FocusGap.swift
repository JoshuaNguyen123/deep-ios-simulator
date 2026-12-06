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
