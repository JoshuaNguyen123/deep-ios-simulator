import EventKit
import XCTest

final class ApplePlanningTests: XCTestCase {
    @MainActor
    func testPlanReadsCalendarAndSyncsOneRemindersList() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test uses a disposable iPhone simulator.")
        #else
        continueAfterFailure = false
        let events = EKEventStore()
        // The simulator workflow grants this test runner access to its disposable stores.
        let canUseCalendar = try await events.requestFullAccessToEvents()
        let canUseReminders = try await events.requestFullAccessToReminders()
        XCTAssertTrue(canUseCalendar)
        XCTAssertTrue(canUseReminders)
        let local = events.sources.first { $0.sourceType == .local }
        let list = EKCalendar(for: .reminder, eventStore: events)
        list.title = "Writing " + String(UUID().uuidString.prefix(5))
        list.source = try XCTUnwrap(events.defaultCalendarForNewReminders()?.source ?? local)
        try events.saveCalendar(list, commit: true)
        defer { try? events.removeCalendar(list, commit: true) }
        let reminder = EKReminder(eventStore: events)
        reminder.title = "Check the references"
        reminder.calendar = list
        try events.save(reminder, commit: true)
        let incomingID = reminder.calendarItemIdentifier

        let tomorrow = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)))
        let calendar = EKCalendar(for: .event, eventStore: events)
        calendar.title = "Deep Calendar Test"
        calendar.source = try XCTUnwrap(local ?? events.defaultCalendarForNewEvents?.source)
        try events.saveCalendar(calendar, commit: true)
        defer { try? events.removeCalendar(calendar, commit: true) }
        let event = EKEvent(eventStore: events)
        event.calendar = calendar
        event.title = "Editorial review"
        event.startDate = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 10, to: tomorrow))
        event.endDate = event.startDate.addingTimeInterval(1800)
        try events.save(event, span: .thisEvent)

        let app = XCUIApplication()
        if ProcessInfo.processInfo.environment["DEEP_INSTALLED_PLANNING_JOURNAL"] != "1" {
            app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
            app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = #"{"version":3,"dailyItems":[],"later":[{"id":"deep-task","title":"Sketch the outline","targetMinutes":25}],"sessions":[]}"#
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Plan"].tap()
        let scope = app.segmentedControls.firstMatch
        scope.buttons["Later"].tap()
        XCTAssertTrue(app.staticTexts["Sketch the outline"].waitForExistence(timeout: 8),
                      "The local task must exist in Deep before connecting its Reminders list.")
        scope.buttons["Tomorrow"].tap()
        let agenda = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Editorial review")).firstMatch
        XCTAssertFalse(agenda.exists)
        let connections = app.buttons["Calendar and Reminders"]
        connections.tap()
        app.buttons["Connect Calendar"].tap()
        XCTAssertTrue(app.buttons["Disconnect Calendar"].waitForExistence(timeout: 8))
        app.buttons["Choose a list"].tap()
        let selected = app.buttons["reminders.list." + list.title]
        XCTAssertTrue(selected.waitForExistence(timeout: 8))
        selected.tap()
        XCTAssertTrue(app.buttons["Disconnect Reminders"].waitForExistence(timeout: 8))
        app.navigationBars["Connections"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(agenda.waitForExistence(timeout: 8))
        photograph(app, "Plan with Apple Calendar")
        scope.buttons["Later"].tap()
        let incomingTitle = app.staticTexts["Check the references"]
        XCTAssertTrue(incomingTitle.waitForExistence(timeout: 8))
        XCTAssertFalse(agenda.exists)
        photograph(app, "Tasks from Reminders")
        app.buttons["Move Check the references"].tap()
        app.buttons["Move to Tomorrow"].tap()

        func readList() async -> [EKReminder] {
            let predicate = events.predicateForReminders(in: [list])
            return await withCheckedContinuation { resume in
                events.fetchReminders(matching: predicate) { resume.resume(returning: $0 ?? []) }
            }
        }
        var rows: [EKReminder] = []
        for _ in 0..<20 {
            rows = await readList()
            if rows.contains(where: { $0.title == "Sketch the outline" }),
               rows.first(where: { $0.calendarItemIdentifier == incomingID })?.dueDateComponents?.day != nil { break }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        XCTAssertEqual(rows.filter { $0.title == "Sketch the outline" }.count, 1)
        let changed = try XCTUnwrap(rows.first { $0.calendarItemIdentifier == incomingID })
        XCTAssertEqual(changed.dueDateComponents?.day, Calendar.current.component(.day, from: tomorrow))
        changed.title = "Review the references"
        try events.save(changed, commit: true)
        scope.buttons["Tomorrow"].tap()
        XCTAssertTrue(app.staticTexts["Review the references"].waitForExistence(timeout: 10))
        connections.tap()
        app.buttons["Disconnect Reminders"].tap()
        app.buttons["Disconnect Calendar"].tap()
        app.navigationBars["Connections"].buttons.element(boundBy: 0).tap()
        XCTAssertFalse(agenda.exists)
        XCTAssertTrue(app.staticTexts["Review the references"].exists)
        let taskLink = try XCTUnwrap(rows.first { $0.title == "Sketch the outline" }?.url)
        XCTAssertEqual(taskLink.absoluteString, "deepfocus://task?id=deep-task")
        let request = ProcessInfo.processInfo.environment["DEEP_REMINDER_REQUEST"].flatMap(UUID.init(uuidString:))
            .map { FileManager.default.temporaryDirectory.appendingPathComponent($0.uuidString) }
        defer { if let request { try? FileManager.default.removeItem(at: request) } }
        if let request {
            // simctl opens the exported address through iOS, as another app would.
            try Data(taskLink.absoluteString.utf8).write(to: request, options: .atomic)
        } else {
            app.open(taskLink)
        }
        waitForDeepTaskLink(in: app)
        XCTAssertTrue(app.navigationBars["Task details"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Sketch the outline"].exists)
        photograph(app, "Open a Reminders task in Deep")
        app.buttons["Move to Today and start"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sketch the outline"].exists)
        #endif
    }

    @MainActor
    func testStartShorterSessionBeforeCalendarEvent() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test creates a temporary simulator event.")
        #else
        continueAfterFailure = false
        let events = EKEventStore()
        let granted = try await events.requestFullAccessToEvents()
        XCTAssertTrue(granted)
        let event = EKEvent(eventStore: events)
        event.calendar = try XCTUnwrap(events.defaultCalendarForNewEvents)
        event.title = "Office hours"
        event.startDate = Date().addingTimeInterval(12 * 60 + 30)
        event.endDate = event.startDate.addingTimeInterval(30 * 60)
        try events.save(event, span: .thisEvent)
        defer { try? events.remove(event, span: .thisEvent) }

        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Plan"].tap()
        app.buttons["Calendar and Reminders"].tap()
        app.buttons["Connect Calendar"].tap()
        XCTAssertTrue(app.buttons["Disconnect Calendar"].waitForExistence(timeout: 8))
        app.navigationBars["Connections"].buttons.element(boundBy: 0).tap()
        app.navigationBars["Plan"].buttons.element(boundBy: 0).tap()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Review problem set")
        let fit = app.buttons["focus.fitBeforeEvent"]
        XCTAssertTrue(fit.waitForExistence(timeout: 8))
        XCTAssertTrue(fit.label.contains("Office hours"))
        photograph(app, "Fit a focus block before class")
        fit.tap()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        pause.tap()
        let value = try XCTUnwrap(app.descendants(matching: .any)["session.countdown"].value as? String)
        let firstNumber = try XCTUnwrap(value.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) })
        XCTAssertTrue((1...12).contains(firstNumber), "Fitted countdown: " + value)
        XCTAssertTrue(app.staticTexts["Review problem set"].exists)
        #endif
    }

    private func photograph(_ app: XCUIApplication, _ title: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
