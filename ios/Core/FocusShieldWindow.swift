import Foundation

/// A nonrepeating Device Activity interval tied to the persisted focus clock.
/// The date components include the absolute date and zone so midnight, travel
/// and daylight-saving transitions don't change the intended deadline.
struct FocusShieldWindow {
    let start: DateComponents
    let end: DateComponents
    let deadline: Date

    init?(_ focus: ActiveFocus?, at now: Date) {
        guard case let .running(deadline) = focus?.clock, deadline > now else { return nil }
        self.deadline = deadline
        // The API accepts whole seconds and requires a 15-minute interval.
        // Backdate short intervals so they still end with the actual timer.
        let endDate = Date(timeIntervalSince1970: ceil(deadline.timeIntervalSince1970))
        let startDate = min(now, endDate.addingTimeInterval(-16 * 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let units: Set<Calendar.Component> = [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second]
        start = calendar.dateComponents(units, from: startDate)
        end = calendar.dateComponents(units, from: endDate)
    }
}
