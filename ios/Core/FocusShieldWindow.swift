import Foundation
#if os(iOS) && !DEEP_NO_SCREEN_TIME
import DeviceActivity
#endif

/// A nonrepeating Device Activity interval tied to the persisted focus clock.
/// The date components include the absolute date and zone so midnight, travel
/// and daylight-saving transitions don't change the intended deadline.
struct FocusShieldWindow {
    let start: DateComponents
    let end: DateComponents
    let releaseWindowEnd: DateComponents
    let deadline: Date

    init?(deadline: Date, at now: Date) {
        guard deadline > now else { return nil }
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
        releaseWindowEnd = calendar.dateComponents(units, from: endDate.addingTimeInterval(16 * 60))
    }

    #if os(iOS) && !DEEP_NO_SCREEN_TIME
    func registration(at now: Date) -> (schedule: DeviceActivitySchedule, releasesAtStart: Bool)? {
        guard deadline > now else { return nil }
        let current = DeviceActivitySchedule(intervalStart: start, intervalEnd: end, repeats: false)
        if let interval = current.nextInterval, interval.start <= now,
           abs(interval.end.timeIntervalSince(deadline)) <= 1 {
            return (current, false)
        }

        // Some system versions only report intervals which have not started.
        // Apply shields now and use a future interval's start as the release.
        let future = DeviceActivitySchedule(intervalStart: end, intervalEnd: releaseWindowEnd, repeats: false)
        if let interval = future.nextInterval, abs(interval.start.timeIntervalSince(deadline)) <= 1 {
            return (future, true)
        }
        return nil
    }
    #endif
}

/// Screen Time starts each process with an undetermined authorization status.
/// While a saved grant is being checked, leave a running block's monitor intact.
struct FocusAccessRecovery {
    enum Decision: Equatable { case request, wait, reconcile }
    private enum Phase { case initial, checking, finished }
    private var phase: Phase = .initial

    mutating func decision(enabled: Bool, hasSelection: Bool, running: Bool, undetermined: Bool) -> Decision {
        guard enabled, hasSelection, running, undetermined else { return .reconcile }
        switch phase {
        case .initial:
            phase = .checking
            return .request
        case .checking: return .wait
        case .finished: return .reconcile
        }
    }

    mutating func finish() { phase = .finished }
}
