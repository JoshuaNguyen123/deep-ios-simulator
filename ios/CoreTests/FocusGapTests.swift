import XCTest
@testable import DeepCore

final class FocusGapTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func event(_ offset: TimeInterval, end: TimeInterval? = nil,
                       allDay: Bool = false, busy: Bool = true) -> AgendaEvent {
        AgendaEvent(id: String(offset), title: "Review", start: now.addingTimeInterval(offset),
                    end: now.addingTimeInterval(end ?? (offset + 900)), allDay: allDay, reservesTime: busy)
    }

    func testFitsWholeMinutesBeforeEarliestBusyEvent() throws {
        let events = [event(20 * 60), event(60, allDay: true), event(30, busy: false), event(10 * 60 + 47)]
        let gap = try XCTUnwrap(FocusGap.beforeNextEvent(in: events, at: now, targetMinutes: 25))
        XCTAssertEqual(gap.minutes, 10)
        XCTAssertEqual(gap.event.id, events[3].id)
        XCTAssertEqual(FocusGap.beforeNextEvent(in: events, at: now.addingTimeInterval(95), targetMinutes: 25)?.minutes, 9)
    }

    func testOmitsSuggestionIfBusyAlreadyTooCloseOrTargetFits() {
        XCTAssertNil(FocusGap.beforeNextEvent(in: [event(-10), event(600)], at: now, targetMinutes: 25))
        XCTAssertNil(FocusGap.beforeNextEvent(in: [event(59)], at: now, targetMinutes: 25))
        XCTAssertNil(FocusGap.beforeNextEvent(in: [event(1500)], at: now, targetMinutes: 25))
        XCTAssertNil(FocusGap.beforeNextEvent(in: [], at: now, targetMinutes: 25))
    }

    func testFittingFirstBlockKeepsPreferredDuration() {
        var journal = Journal()
        journal.addTask(title: "Review notes", minutes: 25, steps: [], startImmediately: true, initialBlockMinutes: 10, now: now)
        XCTAssertEqual(journal.active?.targetSeconds, 600)
        XCTAssertEqual(journal.tasks.first?.minutes, 25)
    }
}
