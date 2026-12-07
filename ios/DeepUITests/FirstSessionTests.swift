import DeviceActivity
import UIKit
import XCTest

extension XCTestCase {
    func waitForDeepTaskLink(in app: XCUIApplication) {
        waitForDeepLink(in: app, destination: app.navigationBars["Task details"])
    }

    func waitForDeepLink(in app: XCUIApplication, destination: XCUIElement) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = system.alerts.firstMatch
        let open = alert.buttons["Open"]
        let namesDeep = NSPredicate(format: "label CONTAINS[c] %@", "Deep")
        // The shell opens the exported link after it discovers the test runner's
        // request. SpringBoard may ask for confirmation before starting Deep.
        let receipt = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            if app.state == .runningForeground && destination.exists { return true }
            if open.exists && open.isHittable &&
                (alert.label.localizedCaseInsensitiveContains("Deep") || alert.staticTexts.matching(namesDeep).firstMatch.exists) {
                open.tap()
            }
            return false
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [receipt], timeout: 55), .completed,
                       "The system link should open its destination in Deep.")
    }
}

final class FirstSessionTests: XCTestCase {
    private func photograph(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func launch(extraArguments: [String] = [], backup: String? = nil, installedJournal: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        if !installedJournal {
            app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
            app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = backup
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        return app
    }

    private func addTask(_ title: String, in app: XCUIApplication, step: String? = nil) {
        app.buttons["Add a task"].tap()
        let field = app.textFields["What will you work on?"]
        field.tap()
        field.typeText(title)
        if let step {
            let steps = app.descendants(matching: .any).matching(identifier: "task.steps").firstMatch
            steps.tap()
            steps.typeText(step)
        }
        app.navigationBars["New task"].buttons["Add"].tap()
    }

    private func beginButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Begin focus")).firstMatch
    }

    @discardableResult
    private func switchToSettings() -> XCUIApplication {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.activate()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10))
        return settings
    }

    private func recordSystem(_ app: XCUIApplication, _ title: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        let hierarchy = XCTAttachment(string: app.debugDescription)
        for attachment in [screenshot, hierarchy] {
            attachment.name = title
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testOpenTheExampleInHistoryAndFollowItsMedianToTheOriginalWriting() throws {
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = "FBC9C594-19CF-45D8-A460-C4B64C7C383D"
        app.launch()
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        app.buttons["insights.period"].tap()
        app.buttons["All time"].tap()
        photograph(app, "Field Notes example — all time")
        let details = app.buttons["Session details"]
        for _ in 0..<5 where !details.isHittable { app.swipeUp() }
        details.tap()
        let pace = app.buttons["insights.pace"]
        for _ in 0..<5 where !pace.isHittable { app.swipeUp() }
        XCTAssertTrue([pace.label, pace.value as? String].compactMap { $0 }.contains { $0.contains("105%") })
        pace.tap()
        photograph(app, "Field Notes example — task pace")
        let bySubject = app.descendants(matching:.any).matching(NSPredicate(format:"label == %@", "By subject")).firstMatch
        for _ in 0..<4 where !bySubject.isHittable { app.swipeUp() }
        bySubject.tap()
        app.buttons["insights.pace.subject.writing"].tap()
        let revision = app.buttons["insights.pace.deep-fictional-field-notes-2026-margin"]
        for _ in 0..<3 where !revision.isHittable { app.swipeUp() }
        revision.tap()
        app.buttons["insights.session.deep-fictional-field-notes-2026-margin-first"].tap()
        let note=app.descendants(matching:.any).matching(identifier:"history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout:6))
        XCTAssertEqual(note.value as? String,"Compare the opening of the earlier draft.")
        photograph(app,"Field Notes example — original writing")
    }

    func testMediumHomeScreenWidgetRestoresTheExactSavedNote() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.buttons["history.entry"].firstMatch.waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func matching(_ label: String) -> XCUIElement {
            system.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        // SpringBoard can put a freshly installed app only in App Library.
        // The gallery is reached by editing any regular Home Screen page.
        XCUIDevice.shared.press(.home)
        let page = system.otherElements["Home screen icons"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        recordSystem(system, "Home Screen before adding Deep")
        let icon = system.icons.allElementsBoundByIndex.first { $0.isHittable && $0.frame.width > 35 && $0.frame.width < 90 }
        if let icon {
            icon.press(forDuration: 1.2)
            recordSystem(system, "Home Screen context actions")
            matching("Edit Home Screen").tap()
        } else {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78)).press(forDuration: 1.6)
        }
        let edit = system.buttons["Edit"].firstMatch
        if edit.waitForExistence(timeout: 5) { edit.tap() }
        recordSystem(system, "Home Screen edit controls")
        let addWidget = system.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Add Widget")).firstMatch
        XCTAssertTrue(addWidget.waitForExistence(timeout: 6))
        addWidget.tap()
        let search = system.searchFields["Search Widgets"]
        recordSystem(system, "Widget library")
        XCTAssertTrue(search.waitForExistence(timeout: 7))
        search.tap()
        search.typeText("Deep")
        recordSystem(system, "Deep widget library search")
        func visible(_ query: XCUIElementQuery) -> XCUIElement? {
            query.allElementsBoundByIndex.first { element in
                element.frame.width > 0 && system.frame.intersects(element.frame) && element.isHittable
            }
        }
        let results = system.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ OR label CONTAINS[c] %@", "Deep", "Pick up where you left off"))
        guard let deep = visible(results) else { XCTFail("The widget library has no visible Deep result"); return }
        deep.tap()
        recordSystem(system, "Deep widget configuration")
        let medium = system.descendants(matching:.any).matching(NSPredicate(format:"label ==[c] %@", "Medium")).allElementsBoundByIndex.first { $0.isHittable }
        if let medium {
            medium.tap()
        } else {
            let from = system.coordinate(withNormalizedOffset:CGVector(dx:0.82,dy:0.49))
            let to = system.coordinate(withNormalizedOffset:CGVector(dx:0.16,dy:0.49))
            from.press(forDuration:0.12,thenDragTo:to)
        }
        recordSystem(system,"The medium pickup widget in Apple's gallery")
        let addButtons = system.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Add Widget"))
        guard let add = visible(addButtons) else { XCTFail("No visible Add Widget action"); return }
        add.tap()
        recordSystem(system, "Widget added in edit mode")
        let done = system.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) && done.isHittable { done.tap() }
        let cards = system.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Trace the first citation."))
        let widgetIcons = system.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS[c] %@ AND value CONTAINS[c] %@", "Deep", "Widget"))
        let installed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            visible(cards) != nil || visible(widgetIcons) != nil
        }, object: nil)
        let result = XCTWaiter.wait(for: [installed], timeout: 25)
        recordSystem(system, "Deep on the actual Home Screen")
        guard result == .completed, let card = visible(cards) ?? visible(widgetIcons) else {
            XCTFail("The Home Screen should contain the newly installed Deep widget.")
            return
        }
        let widgets = widgetIcons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.width > 220 }
        let frame = widgets.first?.frame ?? card.frame
        print("MEDIUM_HOME_WIDGET",frame,"on",system.frame)
        XCTAssertGreaterThan(frame.width/frame.height,1.55)
        XCTAssertGreaterThan(frame.width,system.frame.width * 0.7)
        recordSystem(system,"Medium pickup on the actual Home Screen")
        card.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["session.pickup"].value as? String, "Trace the first citation.")
        photograph(app, "Running from the Home Screen widget")
    }

    func testJotToLaterDuringFocusAndPlanForTomorrow() {
        let app = launch()
        addTask("Read the field notes", in: app)
        beginButton(in: app).tap()
        app.buttons["Pause"].tap()
        let countdown = app.descendants(matching: .any)["session.countdown"]
        let pausedValue = countdown.value as? String
        XCTAssertNotNil(pausedValue)
        app.buttons["Jot a task"].tap()
        let title = app.textFields["What will you work on?"]
        title.tap()
        title.typeText("Check the archive")
        photograph(app, "Jot during focus")
        title.typeText("\n")
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        XCTAssertEqual(countdown.value as? String, pausedValue)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        XCTAssertEqual(countdown.value as? String, pausedValue)
        app.buttons["Back to Today"].tap()
        app.buttons["Plan"].tap()
        let scope = app.segmentedControls
        scope.buttons["Later"].tap()
        XCTAssertTrue(app.staticTexts["Check the archive"].waitForExistence(timeout: 5))
        app.buttons["Move Check the archive"].tap()
        app.buttons["Move to Tomorrow"].tap()
        XCTAssertFalse(app.staticTexts["Check the archive"].exists)
        scope.buttons["Tomorrow"].tap()
        XCTAssertTrue(app.staticTexts["Check the archive"].waitForExistence(timeout: 5))
        photograph(app, "Plan for tomorrow")
        app.buttons["Move Check the archive"].tap()
        app.buttons["Move to Today"].tap()
        scope.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts["Check the archive"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["In focus"].exists)
    }

    func testInsightsRangesPatternsAndTaskDrillDown() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func stamp(_ daysAgo: Int, _ hour: Int) throws -> Int {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: today))
            let date = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day))
            return Int(date.timeIntervalSince1970 * 1000)
        }
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"a","itemId":"chapter","task":"Draft the first chapter","subject":"Writing","startedAt":\(try stamp(1, 9)),"durationSeconds":2700,"targetSeconds":2700,"notes":"Return to the opening paragraph."},
        {"id":"b","itemId":"chapter","task":"Draft the first chapter","subject":"Writing","startedAt":\(try stamp(3, 10)),"durationSeconds":1800,"targetSeconds":1800},
        {"id":"c","itemId":"sources","task":"Review field notes","subject":"Research","startedAt":\(try stamp(2, 15)),"durationSeconds":1200},
        {"id":"d","itemId":"sources","task":"Review field notes","subject":"Research","startedAt":\(try stamp(4, 9)),"durationSeconds":2100,"targetSeconds":2700},
        {"id":"e","itemId":"outline","task":"Outline the argument","subject":"Writing","startedAt":\(try stamp(5, 13)),"durationSeconds":900},
        {"id":"f","itemId":"outline","task":"Outline the argument","subject":"Writing","startedAt":\(try stamp(10, 15)),"durationSeconds":1800}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let total = app.descendants(matching: .any).matching(identifier: "insights.total").firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        func duration(_ value: Int) -> String {
            Duration.seconds(value).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
        }
        XCTAssertTrue(total.label.contains(duration(8700)))
        XCTAssertTrue(app.buttons["insights.share"].exists)
        photograph(app, "Focus insights overview")
        let dates = app.buttons["insights.dates"]
        dates.tap()
        let mostRecentDay = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "insights.date.")).firstMatch
        XCTAssertTrue(mostRecentDay.waitForExistence(timeout: 5))
        mostRecentDay.tap()
        XCTAssertTrue(app.buttons["insights.session.a"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["insights.session.b"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let chart = app.descendants(matching: .any).matching(identifier: "insights.timeline").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.50)).tap()
        let selection = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "View sessions"), object: dates)
        XCTAssertEqual(XCTWaiter.wait(for: [selection], timeout: 5), .completed)
        dates.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "insights.session.")).firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["insights.clearDate"].tap()
        XCTAssertEqual(dates.label, "View dates")
        app.buttons["insights.period"].tap()
        app.buttons["Last 30 days"].tap()
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", duration(10500)), object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed)
        let measures = app.buttons["Session details"]
        measures.tap()
        let target = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Ran to target")).firstMatch
        // List materializes off-screen rows as the user scrolls on a compact iPhone.
        for _ in 0..<3 where !target.exists || !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        photograph(app, "Session measures and targets")
        for _ in 0..<3 where !measures.exists || !measures.isHittable { app.swipeDown() }
        measures.tap()
        let patterns = app.buttons["Focus patterns"]
        if !patterns.isHittable { app.swipeUp() }
        patterns.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Weekday"].waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Weekday"].tap()
        XCTAssertTrue(app.staticTexts["Average by weekday"].firstMatch.exists || app.staticTexts["AVERAGE BY WEEKDAY"].firstMatch.exists)
        photograph(app, "Weekday focus patterns")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let tasks = app.buttons["insights.work"]
        if !tasks.isHittable { app.swipeUp() }
        tasks.tap()
        let grouping = app.segmentedControls
        grouping.buttons["Subject"].tap()
        let writing = app.buttons["insights.group.subject:writing"]
        XCTAssertTrue(writing.waitForExistence(timeout: 5))
        writing.tap()
        XCTAssertTrue(app.buttons["insights.session.a"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        grouping.buttons["Task"].tap()
        let chapter = app.buttons["insights.group.id:chapter"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        photograph(app, "Time by task")
        chapter.tap()
        app.buttons["insights.session.a"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        XCTAssertEqual(note.value as? String, "Return to the opening paragraph.")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let otherSession = app.buttons["insights.session.b"]
        XCTAssertTrue(otherSession.waitForExistence(timeout: 5))
        otherSession.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        note.typeText("Check the appendix.")
        XCTAssertEqual(note.value as? String, "Check the appendix.", "The full note should be visible before saving.")
        app.navigationBars["Session note"].buttons["Save"].tap()
        XCTAssertTrue(otherSession.waitForExistence(timeout: 5))
        otherSession.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "Check the appendix.")

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        app.launch()
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        XCTAssertTrue(total.waitForExistence(timeout: 6))
        photograph(app, "Focus insights at accessibility text size")
        let details = app.buttons["Session details"]
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        XCTAssertTrue(details.isHittable)
        details.tap()
        XCTAssertEqual(details.value as? String, "Expanded")
    }

    func testFocusCardOffersAnImageAndPrivateTextForTheDisplayedPeriod() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func stamp(_ daysAgo: Int) throws -> Int {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: today))
            return Int(day.addingTimeInterval(9 * 3600).timeIntervalSince1970 * 1000)
        }
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"a","task":"Private title","subject":"Private subject","startedAt":\(try stamp(1)),"durationSeconds":2700,"notes":"Private pickup"},
        {"id":"b","task":"Private title","startedAt":\(try stamp(3)),"durationSeconds":1800},
        {"id":"c","task":"Private title","startedAt":\(try stamp(2)),"durationSeconds":1200},
        {"id":"d","task":"Private title","startedAt":\(try stamp(4)),"durationSeconds":2100},
        {"id":"e","task":"Private title","startedAt":\(try stamp(5)),"durationSeconds":900}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let share = app.buttons["insights.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        share.tap()
        let preview = app.descendants(matching: .any).matching(identifier: "insights.card.preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.label.contains("Sessions · 5"))
        XCTAssertFalse(preview.label.localizedCaseInsensitiveContains("Private"))
        let image = app.buttons["insights.card.share"]
        let text = app.buttons["insights.text.share"]
        XCTAssertTrue(image.exists)
        XCTAssertTrue(text.exists)
        photograph(app, "Personal focus card preview")

        #if targetEnvironment(simulator)
        // The packaging workflow saves a real PNG through Files on a disposable simulator.
        if ProcessInfo.processInfo.environment["DEEP_EXPORT_CARD"] == "1" {
            image.tap()
            let files = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "Save to Files")).firstMatch
            for _ in 0..<3 where !files.exists || !files.isHittable { app.swipeUp() }
            XCTAssertTrue(files.waitForExistence(timeout: 8))
            files.tap()
            // Files starts its own document-picker service on first use.
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            let save = picker.buttons["Save"]
            XCTAssertTrue(save.waitForExistence(timeout: 45))
            photograph(app, "Save the dated focus card in Files")
            save.tap()
            let replace = app.alerts.buttons["Replace"]
            if replace.waitForExistence(timeout: 2) { replace.tap() }
            XCTAssertTrue(image.waitForExistence(timeout: 10))
        }
        #endif
        app.navigationBars["Share focus"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
    }

    func testHourOpensTheSessionsAndShowsOnlyThePortionInThatHour() throws {
        let calendar = Calendar.current
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: .now))
        let day = calendar.startOfDay(for: yesterday)
        func stamp(_ hour: Int, _ minute: Int) throws -> Int {
            let value = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day))
            return Int(value.timeIntervalSince1970 * 1000)
        }
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"across","task":"Draft a chapter","startedAt":\(try stamp(8, 30)),"durationSeconds":3600},
        {"id":"short","task":"Read notes","startedAt":\(try stamp(9, 10)),"durationSeconds":1200},
        {"id":"later","task":"File notes","startedAt":\(try stamp(11, 0)),"durationSeconds":1200}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let patterns = app.buttons["Focus patterns"]
        for _ in 0..<3 where !patterns.isHittable { app.swipeUp() }
        patterns.tap()
        let hour = app.buttons["insights.hour.9"]
        for _ in 0..<3 where !hour.isHittable { app.swipeUp() }
        XCTAssertTrue(hour.waitForExistence(timeout: 6))
        hour.tap()
        let across = app.buttons["insights.session.across"]
        XCTAssertTrue(across.waitForExistence(timeout: 6))
        XCTAssertTrue(across.label.contains("30 min"))
        XCTAssertTrue(across.label.contains("in this hour"))
        XCTAssertTrue(app.buttons["insights.session.short"].exists)
        XCTAssertFalse(app.buttons["insights.session.later"].exists)
        photograph(app, "Sessions behind a focus hour")
    }

    func testAQuietDateCanBeLocatedInTheChartAndCleared() {
        let day = Int(Date.now.addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
        let app = launch(backup: """
        {"version":3,"dailyItems":[],"sessions":[{"id":"page","task":"Edit the page","startedAt":\(day),"durationSeconds":1500}]}
        """)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let chart = app.descendants(matching: .any).matching(identifier: "insights.timeline").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 6))
        func record(_ name: String) {
            let image = XCTAttachment(screenshot: chart.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        record("Unselected seven-day chart")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.42)).tap()
        let selected = app.buttons["insights.clearDate"]
        XCTAssertTrue(selected.waitForExistence(timeout: 6))
        XCTAssertTrue((selected.value as? String)?.contains("0 sec") == true)
        record("Quiet date selected on the chart")
        selected.tap()
        XCTAssertFalse(selected.exists)
    }

    func testDeliveredPickupOpensTheOlderNoteAfterDeepWasTerminated() throws {
        continueAfterFailure = false
        executionTimeAllowance = 7 * 60
        let app = launch(installedJournal: true)
        app.tabBars.buttons["History"].tap()
        let source = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "history.entry", "Compare line seven with the original.")).firstMatch
        for _ in 0..<4 where !source.isHittable { app.swipeUp() }
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        let cancel = app.buttons["Cancel pickup reminder"]
        for _ in 0..<4 where !cancel.isHittable { app.swipeUp() }
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), "The original saved session carries the user's requested pickup time.")
        app.navigationBars["Session note"].buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 6))
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = system.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Compare line seven with the original.")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 195), system.debugDescription)
        let observed = XCTAttachment(string: system.debugDescription)
        observed.name = "The Home Screen with the actual delivered alert"
        observed.lifetime = .keepAlways
        add(observed)
        photograph(system, "Actual delivered pickup for the earlier paragraph")
        print("DELIVERED_PICKUP Home Screen banner", banner.frame, banner.label)
        banner.tap()
        let original = app.navigationBars["Session note"]
        if !original.waitForExistence(timeout: 4) {
            let open = system.buttons["Open"]
            if open.isHittable { open.tap() }
            else if banner.isHittable { banner.tap() }
        }
        XCTAssertTrue(original.waitForExistence(timeout: 12), "After touching the actual delivered notification: " + system.debugDescription)
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertEqual(note.value as? String, "Compare line seven with the original.")
        let resume = app.buttons["Move to Today and resume"]
        for _ in 0..<4 where !resume.isHittable { app.swipeUp() }
        resume.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["session.pickup"].value as? String, "Compare line seven with the original.")
        print("DELIVERED_PICKUP The cold-launched app followed the delivered reminder to the correct older note and resumed it.")
        photograph(app, "Resumed the exact writing note from the delivered notification")
    }

    func testSelectDesktopBackupsTogetherUsingTheAppleOpenButton() throws {
        let app = launch()
        let history = app.tabBars.buttons["History"]
        history.tap()
        func choose(_ names:[String], receipt:String) throws {
            app.buttons["Import Deep backup"].tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout:40))
            func named(_ fragment:String) -> XCUIElement {
                app.cells.matching(NSPredicate(format:"label BEGINSWITH[c] %@",fragment)).firstMatch
            }
            let folder=named("Deep transfer samples")
            let local=app.cells["DOC.sidebar.item.On My iPhone"]
            // Files can reopen in Recents, the folder itself, or the explicit Locations sidebar.
            for _ in 0..<8 {
                if local.isHittable { local.tap(); continue }
                if named(names[0]).isHittable { break }
                if folder.isHittable { folder.tap(); continue }
                if picker.buttons["On My iPhone"].isHittable { picker.buttons["On My iPhone"].tap(); continue }
                if picker.buttons["Browse"].isHittable { picker.buttons["Browse"].tap(); continue }
                let browse=app.tabBars.buttons["Browse"]
                if browse.isHittable { browse.tap() }
                if !named(names[0]).exists && !folder.exists { _ = local.waitForExistence(timeout:2) }
            }
            XCTAssertTrue(named(names[0]).waitForExistence(timeout:12),app.debugDescription)
            if names.count > 1 {
                // This particular public folder contains precisely the two genuine backup files.
                let selectAll=app.buttons["Select All"]
                XCTAssertTrue(selectAll.isHittable,app.debugDescription)
                selectAll.tap()
            } else {
                let file=named(names[0])
                let label=file.staticTexts.matching(NSPredicate(format:"label BEGINSWITH[c] %@",names[0])).firstMatch
                if label.isHittable { label.tap() } else { file.tap() }
            }
            photograph(app,"Selected documents before opening the backup")
            let snapshot=XCTAttachment(string:app.debugDescription)
            snapshot.name="Available native document confirmation actions"; snapshot.lifetime = .keepAlways; add(snapshot)
            let confirm=app.buttons.matching(NSPredicate(format:"label ==[c] %@ OR label ==[c] %@", "Open", "Add")).allElementsBoundByIndex.first { $0.isHittable && $0.isEnabled }
            if let confirm { confirm.tap() }
            let alert=app.alerts["Deep"]
            XCTAssertTrue(alert.waitForExistence(timeout:20),app.debugDescription)
            XCTAssertTrue(alert.staticTexts[receipt].exists,alert.debugDescription)
            photograph(app,"Result of opening selected desktop backups")
            alert.buttons["OK"].tap()
        }
        try choose(["Deep starter"],receipt:"Added 1 focus session.")
        let row=app.descendants(matching:.any).matching(identifier:"history.entry").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:10)); row.tap()
        let text=app.descendants(matching:.any).matching(identifier:"history.note").firstMatch
        text.tap(); text.typeText("Carry the margin note.")
        app.navigationBars.buttons["Save"].tap()
        try choose(["Deep starter","Deep research archive"],receipt:"Added 7 focus sessions. Updated desktop details for 1 saved session.")
        app.terminate();app.launch();history.tap()
        try choose(["Deep research archive","Deep starter"],receipt:"Your journal is up to date with these backups.")
    }

    func testChooseTheWholeDesktopExportFromAnEmptyHistory() throws {
        let app = launch()
        let history = app.tabBars.buttons["History"]
        history.tap()
        func choose(_ names:[String], receipt:String) throws {
            app.buttons["Import Deep backup"].tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout:40))
            func named(_ fragment:String) -> XCUIElement {
                app.cells.matching(NSPredicate(format:"label BEGINSWITH[c] %@",fragment)).firstMatch
            }
            let folder=named("Deep transfer samples")
            let local=app.cells["DOC.sidebar.item.On My iPhone"]
            // Files can reopen in Recents, the folder itself, or the explicit Locations sidebar.
            for _ in 0..<8 {
                if local.isHittable { local.tap(); continue }
                if named(names[0]).isHittable { break }
                if folder.isHittable { folder.tap(); continue }
                if picker.buttons["On My iPhone"].isHittable { picker.buttons["On My iPhone"].tap(); continue }
                if picker.buttons["Browse"].isHittable { picker.buttons["Browse"].tap(); continue }
                let browse=app.tabBars.buttons["Browse"]
                if browse.isHittable { browse.tap() }
                if !named(names[0]).exists && !folder.exists { _ = local.waitForExistence(timeout:2) }
            }
            XCTAssertTrue(named(names[0]).waitForExistence(timeout:12),app.debugDescription)
            if names.count > 1 {
                // This particular public folder contains precisely the two genuine backup files.
                let selectAll=app.buttons["Select All"]
                XCTAssertTrue(selectAll.isHittable,app.debugDescription)
                selectAll.tap()
            } else {
                let file=named(names[0])
                let label=file.staticTexts.matching(NSPredicate(format:"label BEGINSWITH[c] %@",names[0])).firstMatch
                if label.isHittable { label.tap() } else { file.tap() }
            }
            photograph(app,"Selected documents before opening the backup")
            let snapshot=XCTAttachment(string:app.debugDescription)
            snapshot.name="Available native document confirmation actions"; snapshot.lifetime = .keepAlways; add(snapshot)
            let confirm=app.buttons.matching(NSPredicate(format:"label ==[c] %@ OR label ==[c] %@", "Open", "Add")).allElementsBoundByIndex.first { $0.isHittable && $0.isEnabled }
            if let confirm { confirm.tap() }
            let fresh = XCUIApplication(bundleIdentifier:"com.example.DeepFocus")
            let alert = fresh.alerts["Deep"]
            XCTAssertTrue(alert.waitForExistence(timeout:110),fresh.debugDescription)
            print("NATIVE_FILE_PROVIDER Delivered selected full archive",names)
            XCTAssertTrue(alert.staticTexts[receipt].exists,alert.debugDescription)
            photograph(app,"Result of opening selected desktop backups")
            alert.buttons["OK"].tap()
        }
        try choose(["Deep research archive"],receipt:"Added 8 focus sessions.")
        app.terminate();app.launch();history.tap()
        try choose(["Deep research archive"],receipt:"Your journal is up to date with this backup.")
        XCTAssertGreaterThan(app.buttons.matching(identifier:"history.entry").count,1)
    }

    func testOpenTwoDesktopBackupsFromAnotherAppThroughTheNativeOpenInMenu() throws {
        let app = XCUIApplication()
        app.launch()
        app.terminate()
        let library = XCUIApplication(bundleIdentifier: "org.example.deepqa.TransferLibrary")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func open(_ name: String, receipt: String) throws {
            library.activate()
            let button = library.buttons["Open " + name]
            XCTAssertTrue(button.waitForExistence(timeout: 15),library.debugDescription)
            button.tap()
            let match = NSPredicate(format:"label ==[c] %@ OR label ==[c] %@ OR label ==[c] %@", "Deep", "Open in Deep", "Copy to Deep")
            func deepChoice() -> XCUIElement? {
                for owner in [library,system] {
                    let result = owner.descendants(matching:.any).matching(match).allElementsBoundByIndex.first { $0.isHittable }
                    if let result { return result }
                }
                return nil
            }
            let activities = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in deepChoice() != nil },object:nil)
            if XCTWaiter.wait(for:[activities],timeout:5) != .completed {
                let more = library.buttons.matching(NSPredicate(format:"label ==[c] %@", "More")).firstMatch
                if more.isHittable { more.tap() }
            }
            let select = try XCTUnwrap(deepChoice(),library.debugDescription + "\n" + system.debugDescription)
            photograph(library,"Choose Deep in Apple’s document handoff")
            select.tap()
            let receiver = XCUIApplication(bundleIdentifier:"com.example.DeepFocus")
            let result = receiver.alerts["Deep"]
            waitForDeepLink(in:receiver,destination:result)
            XCTAssertTrue(result.waitForExistence(timeout:12),receiver.debugDescription)
            XCTAssertTrue(result.staticTexts[receipt].exists,result.debugDescription)
            photograph(receiver,"Desktop backup received from the system — " + name)
            result.buttons["OK"].tap()
            XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout:6))
        }
        try open("Deep starter", receipt:"Added 1 focus session.")
        let first = app.descendants(matching:.any).matching(identifier:"history.entry").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout:6))
        first.tap()
        let text = app.descendants(matching:.any).matching(identifier:"history.note").firstMatch
        text.tap()
        text.typeText("Carry the margin note.")
        app.navigationBars.buttons["Save"].tap()
        app.terminate()
        try open("Deep research archive", receipt:"Added 7 focus sessions. Updated desktop details for 1 saved session.")
        app.terminate()
        try open("Deep research archive", receipt:"Your journal is up to date with this backup.")
        XCTAssertGreaterThan(app.buttons.matching(identifier:"history.entry").count,1)
    }

    func testChooseCopySavedByAppleFilesAndReopenFromRecents() throws {
        let library = XCUIApplication(bundleIdentifier: "org.example.deepqa.TransferLibrary")
        library.launch()
        let export = library.buttons["Save Deep research archive"]
        XCTAssertTrue(export.waitForExistence(timeout: 12))
        export.tap()
        let savePicker = library.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        let save = savePicker.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 45), library.debugDescription)
        photograph(library,"Apple Files destination for the creator archive")
        save.tap()
        let replace = library.alerts.buttons["Replace"]
        if replace.waitForExistence(timeout: 2) { replace.tap() }
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        library.terminate()
        let app = launch()
        for expected in ["Added 8 focus sessions.", "Your journal is up to date with this backup."] {
            app.tabBars.buttons["History"].tap()
            app.buttons["Import Deep backup"].tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout: 45))
            let file = app.cells.matching(NSPredicate(format:"label BEGINSWITH[c] %@", "Saved Deep research archive")).firstMatch
            if !file.exists {
                let recent = app.tabBars.buttons["Recents"]
                if recent.isHittable { recent.tap() }
            }
            if !file.waitForExistence(timeout: 4) {
                let browse = app.tabBars.buttons["Browse"]
                if browse.isHittable { browse.tap() }
                let local = app.descendants(matching:.any).matching(NSPredicate(format:"label ==[c] %@", "On My iPhone")).firstMatch
                if !local.isHittable && picker.buttons["Browse"].isHittable { picker.buttons["Browse"].tap() }
                if local.isHittable { local.tap() }
                if !file.exists {
                    let downloads = app.cells.matching(NSPredicate(format:"label BEGINSWITH[c] %@", "Downloads")).firstMatch
                    if downloads.isHittable { downloads.tap() }
                }
            }
            XCTAssertTrue(file.waitForExistence(timeout: 20),app.debugDescription)
            photograph(app,"Saved JSON immediately before tapping")
            let filename = file.staticTexts.matching(NSPredicate(format:"label BEGINSWITH[c] %@", "Saved Deep research archive")).firstMatch
            if filename.isHittable { filename.tap() } else { file.tap() }
            let result = app.alerts["Deep"]
            if !result.waitForExistence(timeout: 5), picker.exists {
                let open = picker.buttons["Open"]
                if open.isHittable { open.tap() }
                else if file.isHittable {
                    file.press(forDuration: 1.2)
                    photograph(app,"Available native document actions")
                    let use = app.buttons.matching(NSPredicate(format:"label ==[c] %@", "Open")).firstMatch
                    if use.isHittable { use.tap() }
                }
            }
            XCTAssertTrue(result.waitForExistence(timeout: 20),app.debugDescription)
            XCTAssertTrue(result.staticTexts[expected].exists,result.debugDescription)
            result.buttons["OK"].tap()
            XCTAssertGreaterThan(app.buttons.matching(identifier:"history.entry").count,1)
            app.terminate()
            app.launch()
        }
    }

    func testImportOriginalDesktopFileFirstAndAgainAfterColdLaunch() throws {
        let app = launch()
        app.tabBars.buttons["History"].tap()
        func choose(_ name: String, expected: String) {
            app.buttons["Import Deep backup"].tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout: 40))
            let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] %@",name)).firstMatch
            let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Deep transfer samples")).firstMatch
            if !file.exists {
                let browse = app.tabBars.buttons["Browse"]
                if browse.isHittable { browse.tap() }
                let library = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "On My iPhone")).firstMatch
                if !folder.exists {
                    if !library.isHittable, picker.buttons["Browse"].isHittable { picker.buttons["Browse"].tap() }
                    if library.isHittable { library.tap() }
                }
                XCTAssertTrue(folder.waitForExistence(timeout: 20),app.debugDescription)
                folder.tap()
            }
            XCTAssertTrue(file.waitForExistence(timeout: 20),app.debugDescription)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "File provider before opening " + name
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            let result = app.alerts["Deep"]
            let anchor = app.coordinate(withNormalizedOffset: .zero)
            let rect = file.frame
            let point = anchor.withOffset(CGVector(dx: rect.midX, dy: rect.minY + min(38, rect.height / 3)))
            print("DOCUMENT_PICKER visible file", name, "at", rect, "enabled", file.isEnabled, "hittable", file.isHittable)
            point.tap()
            if !result.waitForExistence(timeout: 4), picker.exists {
                let open = picker.buttons["Open"]
                if open.exists && open.isHittable { open.tap() }
            }
            if !result.waitForExistence(timeout: 4), picker.exists {
                photograph(app, "Public file location after tapping " + name)
                let parent = picker.buttons["On My iPhone"]
                if parent.isHittable {
                    parent.tap()
                    if folder.waitForExistence(timeout: 8) { folder.tap() }
                }
                XCTAssertTrue(file.waitForExistence(timeout: 8),app.debugDescription)
                file.tap()
                let open = picker.buttons["Open"]
                if open.exists && open.isHittable { open.tap() }
            }
            XCTAssertTrue(result.waitForExistence(timeout: 25), app.debugDescription)
            XCTAssertTrue(result.staticTexts[expected].exists,result.debugDescription)
            photograph(app, "Desktop import receipt — " + name)
            result.buttons["OK"].tap()
        }
        choose("Deep research archive",expected:"Added 8 focus sessions.")
        app.terminate()
        app.launch()
        app.tabBars.buttons["History"].tap()
        choose("Deep research archive",expected:"Your journal is up to date with this backup.")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "history.entry").count, 1)
    }

    func testImportDesktopJSONViaFilesThenEnrichExistingNotes() throws {
        let app = launch()
        app.tabBars.buttons["History"].tap()
        func choose(_ name: String, expected: String) {
            app.buttons["Import Deep backup"].tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout: 40))
            let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] %@",name)).firstMatch
            let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Deep transfer samples")).firstMatch
            if !file.exists {
                let browse = app.tabBars.buttons["Browse"]
                if browse.isHittable { browse.tap() }
                let library = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", "On My iPhone")).firstMatch
                if !folder.exists {
                    if !library.isHittable, picker.buttons["Browse"].isHittable { picker.buttons["Browse"].tap() }
                    if library.isHittable { library.tap() }
                }
                XCTAssertTrue(folder.waitForExistence(timeout: 20),app.debugDescription)
                folder.tap()
            }
            XCTAssertTrue(file.waitForExistence(timeout: 20),app.debugDescription)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "File provider before opening " + name
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            let result = app.alerts["Deep"]
            let anchor = app.coordinate(withNormalizedOffset: .zero)
            let rect = file.frame
            let point = anchor.withOffset(CGVector(dx: rect.midX, dy: rect.minY + min(38, rect.height / 3)))
            print("DOCUMENT_PICKER visible file", name, "at", rect, "enabled", file.isEnabled, "hittable", file.isHittable)
            point.tap()
            if !result.waitForExistence(timeout: 4), picker.exists {
                let open = picker.buttons["Open"]
                if open.exists && open.isHittable { open.tap() }
            }
            if !result.waitForExistence(timeout: 4), picker.exists {
                photograph(app, "Public file location after tapping " + name)
                let parent = picker.buttons["On My iPhone"]
                if parent.isHittable {
                    parent.tap()
                    if folder.waitForExistence(timeout: 8) { folder.tap() }
                }
                XCTAssertTrue(file.waitForExistence(timeout: 8),app.debugDescription)
                file.tap()
                let open = picker.buttons["Open"]
                if open.exists && open.isHittable { open.tap() }
            }
            XCTAssertTrue(result.waitForExistence(timeout: 25), app.debugDescription)
            XCTAssertTrue(result.staticTexts[expected].exists,result.debugDescription)
            photograph(app, "Desktop import receipt — " + name)
            result.buttons["OK"].tap()
        }
        choose("Deep starter",expected:"Added 1 focus session.")
        app.descendants(matching: .any).matching(identifier:"history.entry").firstMatch.tap()
        let text = app.descendants(matching: .any).matching(identifier:"history.note").firstMatch
        text.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        text.typeText("Carry the margin note.")
        XCTAssertEqual(text.value as? String,"Carry the margin note.")
        app.navigationBars["Session note"].buttons["Save"].tap()
        choose("Deep research archive",expected:"Added 7 focus sessions. Updated desktop details for 1 saved session.")
        choose("Deep research archive",expected:"Your journal is up to date with this backup.")
        let search = app.searchFields.firstMatch
        if !search.isHittable { app.swipeDown() }
        search.tap()
        search.typeText("margin\n")
        let source = app.descendants(matching:.any).matching(identifier:"history.entry").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(source.label.contains("Carry the margin note."))
    }

    func testCompactTaskPaceSupportsLargerTextAndItsSourceNotes() throws {
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: .now))
        let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -10, to: yesterday))
        let day = calendar.dateComponents([.year, .month, .day], from: yesterday)
        let key = String(format: "%04d-%02d-%02d", try XCTUnwrap(day.year), try XCTUnwrap(day.month), try XCTUnwrap(day.day))
        let titles = ["Revision", "Revision", "Proofread", "Verify sources", "Draw the map", "File the draft"]
        let durations = [100, 540, 600, 660, 1200, 1500]
        let tasks: [[String: Any]] = titles.enumerated().map { index, title in
            ["id": "t\(index)", "day": key, "title": title, "done": true, "targetMinutes": 10]
        }
        var sessions: [[String: Any]] = titles.enumerated().map { index, title in
            ["id": "s\(index)", "itemId": "t\(index)", "task": title, "subject": [0, 2, 3].contains(index) ? "Writing" : "Research",
             "startedAt": Int(yesterday.timeIntervalSince1970 * 1000), "durationSeconds": durations[index]]
        }
        sessions.append(["id": "old", "itemId": "t0", "task": "Revision", "subject": "Writing",
                         "startedAt": Int(earlier.timeIntervalSince1970 * 1000), "durationSeconds": 200,
                         "notes": "Compare the opening of the earlier draft."])
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": tasks, "sessions": sessions])
        let app = launch(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], backup: try XCTUnwrap(String(data: data, encoding: .utf8)))
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let details = app.buttons["Session details"]
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        details.tap()
        let pace = app.buttons["insights.pace"]
        for _ in 0..<3 where !pace.isHittable { app.swipeUp() }
        XCTAssertTrue(pace.waitForExistence(timeout: 6))
        XCTAssertTrue([pace.label, pace.value as? String].compactMap { $0 }.contains { $0.contains("105%") })
        pace.tap()
        XCTAssertTrue(app.navigationBars["Task pace"].waitForExistence(timeout: 6))
        photograph(app, "Task pace at the largest supported text size")
        try app.performAccessibilityAudit(for: [.hitRegion, .textClipped, .sufficientElementDescription])
        let basis = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Based on 6 finished tasks")).firstMatch
        for _ in 0..<3 where !basis.isHittable { app.swipeUp() }
        XCTAssertTrue(basis.exists)
        let subjects = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "By subject")).firstMatch
        for _ in 0..<3 where !subjects.isHittable { app.swipeUp() }
        subjects.tap()
        let byWriting = app.buttons["insights.pace.subject.writing"]
        for _ in 0..<2 where !byWriting.isHittable { app.swipeUp() }
        byWriting.tap()
        let writing = app.buttons["insights.pace.t0"]
        for _ in 0..<4 where !writing.isHittable { app.swipeUp() }
        XCTAssertTrue(writing.label.contains("Writing"))
        XCTAssertFalse(app.buttons["insights.pace.t1"].exists)
        writing.tap()
        XCTAssertFalse(app.buttons["insights.session.s1"].exists)
        app.buttons["insights.session.old"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        XCTAssertEqual(note.value as? String, "Compare the opening of the earlier draft.")
    }

    func testPlanAndTimerCanReachThisTasksEarlierWork() throws {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.calendar = Calendar(identifier: .gregorian)
        date.dateFormat = "yyyy-MM-dd"
        let today = date.string(from: .now)
        let previous = Int(Date.now.addingTimeInterval(-86_400).timeIntervalSince1970 * 1000)
        let backup = """
        {"version":3,"dailyItems":[
        {"id":"atlas","day":"\(today)","title":"Revise the atlas","targetMinutes":25},
        {"id":"map","day":"\(today)","title":"Check the map","targetMinutes":25},
        {"id":"fresh","day":"\(today)","title":"Open the letters","targetMinutes":25}],
        "sessions":[
        {"id":"earlier","itemId":"atlas","task":"Revision","startedAt":\(previous-3600000),"durationSeconds":600,"notes":"Read the first margin note."},
        {"id":"later","itemId":"atlas","task":"Revision","startedAt":\(previous),"durationSeconds":1200,"notes":"Check the last paragraph."},
        {"id":"elsewhere","itemId":"map","task":"Revision","startedAt":\(previous),"durationSeconds":3600,"notes":"Another project."}]}
        """
        let app = launch(backup: backup)
        app.buttons["Plan"].tap()
        app.buttons["Move Open the letters"].tap()
        app.buttons["Task details"].tap()
        let history = app.buttons["task.previousSessions"]
        XCTAssertTrue(app.navigationBars["Task details"].waitForExistence(timeout: 5))
        XCTAssertFalse(history.exists)
        app.navigationBars["Task details"].buttons["Done"].tap()
        app.buttons["Move Revise the atlas"].tap()
        app.buttons["Task details"].tap()
        if !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 6))
        XCTAssertTrue([history.label, history.value as? String].compactMap { $0 }.contains { $0.contains("30") })
        history.tap()
        let older = app.buttons["insights.session.earlier"]
        XCTAssertTrue(older.waitForExistence(timeout: 6))
        XCTAssertTrue(older.label.contains("Read the first margin note."))
        XCTAssertTrue(app.buttons["insights.session.later"].label.contains("Check the last paragraph."))
        XCTAssertFalse(app.buttons["insights.session.elsewhere"].exists)
        photograph(app, "Earlier work on the selected task")
        older.tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertEqual(note.value as? String, "Read the first margin note.")
        note.tap()
        note.typeText(" Keep it.")
        let edited = try XCTUnwrap(note.value as? String)
        XCTAssertEqual(edited.replacingOccurrences(of: " Keep it.", with: ""), "Read the first margin note.")
        app.navigationBars["Session note"].buttons["Save"].tap()
        XCTAssertTrue(older.waitForExistence(timeout: 6))
        XCTAssertTrue(older.label.contains("Keep it."))
        app.navigationBars["Previous sessions"].buttons.element(boundBy: 0).tap()
        let start = app.buttons["Start focus"]
        if !start.isHittable { app.swipeDown() }
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 6))
        app.buttons["Session options"].tap()
        app.buttons["Task details"].tap()
        if !history.isHittable { app.swipeUp() }
        history.tap()
        XCTAssertTrue(older.waitForExistence(timeout: 6))
        older.tap()
        XCTAssertEqual(note.value as? String, edited.trimmingCharacters(in: .whitespacesAndNewlines))
        app.buttons["Return to focus"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 6))
    }

    func testFinishedTaskPaceOpensFocusLoggedBeforeTheSelectedWeek() throws {
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: .now))
        let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -10, to: yesterday))
        let day = calendar.dateComponents([.year, .month, .day], from: yesterday)
        let key = String(format: "%04d-%02d-%02d", try XCTUnwrap(day.year), try XCTUnwrap(day.month), try XCTUnwrap(day.day))
        let titles = ["Revision", "Revision", "Proofread", "Verify sources", "Draw the map", "File the draft"]
        let durations = [100, 540, 600, 660, 1200, 1500]
        let tasks: [[String: Any]] = titles.enumerated().map { index, title in
            ["id": "t\(index)", "day": key, "title": title, "done": true, "targetMinutes": 10]
        }
        var sessions: [[String: Any]] = titles.enumerated().map { index, title in
            ["id": "s\(index)", "itemId": "t\(index)", "task": title, "subject": [0, 2, 3].contains(index) ? "Writing" : "Research",
             "startedAt": Int(yesterday.timeIntervalSince1970 * 1000), "durationSeconds": durations[index]]
        }
        sessions.append(["id": "old", "itemId": "t0", "task": "Revision", "subject": "Writing",
                         "startedAt": Int(earlier.timeIntervalSince1970 * 1000), "durationSeconds": 200,
                         "notes": "Compare the opening of the earlier draft."])
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": tasks, "sessions": sessions])
        let app = launch(backup: try XCTUnwrap(String(data: data, encoding: .utf8)))
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let details = app.buttons["Session details"]
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        details.tap()
        let pace = app.buttons["insights.pace"]
        for _ in 0..<3 where !pace.isHittable { app.swipeUp() }
        XCTAssertTrue(pace.waitForExistence(timeout: 6))
        XCTAssertTrue([pace.label, pace.value as? String].compactMap { $0 }.contains { $0.contains("105%") })
        pace.tap()
        XCTAssertTrue(app.navigationBars["Task pace"].waitForExistence(timeout: 6))
        photograph(app, "Task pace and the original time targets")
        let basis = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Based on 6 finished tasks")).firstMatch
        for _ in 0..<3 where !basis.isHittable { app.swipeUp() }
        XCTAssertTrue(basis.exists)
        let subjects = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "By subject")).firstMatch
        for _ in 0..<3 where !subjects.isHittable { app.swipeUp() }
        subjects.tap()
        let byWriting = app.buttons["insights.pace.subject.writing"]
        for _ in 0..<2 where !byWriting.isHittable { app.swipeUp() }
        byWriting.tap()
        let writing = app.buttons["insights.pace.t0"]
        for _ in 0..<4 where !writing.isHittable { app.swipeUp() }
        XCTAssertTrue(writing.label.contains("Writing"))
        XCTAssertFalse(app.buttons["insights.pace.t1"].exists)
        writing.tap()
        XCTAssertFalse(app.buttons["insights.session.s1"].exists)
        app.buttons["insights.session.old"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        XCTAssertEqual(note.value as? String, "Compare the opening of the earlier draft.")
    }

    func testSameNamedTasksShowTheirSubjectsAndOpenTheirOwnNotes() {
        let yesterday = Int(Date.now.addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"draft","itemId":"chapter","task":"Revision","subject":"Writing","startedAt":\(yesterday),"durationSeconds":1200,"notes":"Move the final paragraph."},
        {"id":"proof","itemId":"fieldwork","task":"Revision","subject":"Research","startedAt":\(yesterday),"durationSeconds":600,"notes":"Recheck the primary source."}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let tasks = app.buttons["insights.work"]
        for _ in 0..<3 where !tasks.isHittable { app.swipeUp() }
        tasks.tap()
        let research = app.buttons["insights.group.id:fieldwork"]
        XCTAssertTrue(research.waitForExistence(timeout: 6))
        XCTAssertTrue(research.label.contains("Research"))
        XCTAssertTrue(app.buttons["insights.group.id:chapter"].label.contains("Writing"))
        photograph(app, "Two projects with the same task name")
        research.tap()
        XCTAssertFalse(app.buttons["insights.session.draft"].exists)
        app.buttons["insights.session.proof"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        XCTAssertEqual(note.value as? String, "Recheck the primary source.")
    }

    func testQuietWeekOpensTheMostRecentYearAndItsOriginalNote() throws {
        let calendar = Calendar.current
        let thisYear = try XCTUnwrap(calendar.dateInterval(of: .year, for: .now))
        let previous = try XCTUnwrap(calendar.dateInterval(of: .year, for: thisYear.start.addingTimeInterval(-1)))
        let source = previous.start.addingTimeInterval(70 * 86400 + 43200)
        let older = previous.start.addingTimeInterval(-70 * 86400)
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"latest","task":"Read the first edition","startedAt":\(Int(source.timeIntervalSince1970 * 1000)),"durationSeconds":1020,"notes":"Compare line seven."},
        {"id":"older","task":"Separate manuscript","startedAt":\(Int(older.timeIntervalSince1970 * 1000)),"durationSeconds":600}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let recent = app.buttons["insights.lastActiveYear"]
        XCTAssertTrue(recent.waitForExistence(timeout: 8))
        let total = app.descendants(matching: .any).matching(identifier: "insights.total").firstMatch
        XCTAssertTrue(total.label.contains("0 sec"))
        photograph(app, "A quiet week with a direct route to earlier work")
        recent.tap()
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "17 min"), object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
        XCTAssertFalse(recent.exists)
        app.buttons["insights.dates"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "insights.date.")).firstMatch.tap()
        app.buttons["insights.session.latest"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        XCTAssertEqual(note.value as? String, "Compare line seven.")
    }

    func testAnnualFocusCardShowsTheSelectedYearsDailyRecord() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 1, day: 1, hour: 9)))
        var sessions: [[String: Any]] = []
        for day in stride(from: 0, through: 360, by: 3) {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: day, to: start))
            sessions.append(["id": "s\(day)", "task": "Personal draft",
                             "startedAt": Int(date.timeIntervalSince1970 * 1000), "durationSeconds": (day % 8 + 1) * 600])
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": [], "sessions": sessions] as [String: Any])
        let app = launch(backup: try XCTUnwrap(String(data: data, encoding: .utf8)))
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        app.buttons["insights.period"].tap()
        app.buttons["2024"].tap()
        let share = app.buttons["insights.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        let preview = app.descendants(matching: .any).matching(identifier: "insights.card.preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 8))
        XCTAssertTrue(preview.label.contains("Most in a day"))
        XCTAssertTrue(preview.label.contains("121 of 366"))
        XCTAssertFalse(preview.label.contains("Personal draft"))
        photograph(app, "Year in focus calendar")
    }

    func testDesktopSessionPatternsOpenTheSourceMoodAndInterruptionCount() throws {
        let moods: [Int?] = [7, 8, 6, 9, 8, nil, 5, 7]
        let sessions: [[String: Any]] = moods.enumerated().map { index, mood in
            var row: [String: Any] = ["id": "desk-\(index)", "task": "Writing — Private field study", "subject": "Writing",
                                      "startedAt": Int(Date().addingTimeInterval(-Double(9 - index) * 86400).timeIntervalSince1970 * 1000),
                                      "durationSeconds": (index + 1) * 300, "interruptions": index % 3]
            if let mood { row["mood"] = mood }
            return row
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": [], "sessions": sessions] as [String: Any])
        let app = launch(backup: try XCTUnwrap(String(data: data, encoding: .utf8)))
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        app.buttons["insights.period"].tap()
        app.buttons["All time"].tap()
        let patterns = app.buttons["Focus patterns"]
        for _ in 0..<4 where !patterns.isHittable { app.swipeUp() }
        patterns.tap()
        let desktop = app.buttons["insights.desktop"]
        for _ in 0..<8 where !desktop.isHittable { app.swipeUp() }
        desktop.tap()
        let mood = app.descendants(matching: .any).matching(identifier: "insights.desktop.mood").firstMatch
        let rate = app.descendants(matching: .any).matching(identifier: "insights.desktop.interruptions").firstMatch
        XCTAssertTrue(mood.waitForExistence(timeout: 6))
        XCTAssertTrue(mood.label.contains("7.1"), mood.label)
        XCTAssertTrue(rate.label.contains("2.3"), rate.label)
        photograph(app, "Private desktop session patterns")
        let source = app.buttons["insights.session.desk-3"]
        for _ in 0..<5 where !source.isHittable { app.swipeUp() }
        XCTAssertTrue(source.label.contains("Mood 9/10"))
        source.tap()
        let details = app.descendants(matching: .any).matching(identifier: "Desktop details").firstMatch
        for _ in 0..<4 where !details.isHittable { app.swipeUp() }
        details.tap()
        let rating = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "9 of 10")).firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
    }

    func testHistoryFindsPickupNotesAndFiltersTheTotal() {
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"a","task":"Revise the introduction","subject":"Research","startedAt":1765011600000,"durationSeconds":1500,"notes":"Check the archive."},
        {"id":"b","task":"Sort archive sources","startedAt":1765015200000,"durationSeconds":600}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        let day = app.descendants(matching: .any).matching(identifier: "history.dayTotal").firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertTrue(day.label.contains("35 min"))
        let filter = app.descendants(matching: .any).matching(identifier: "history.notesOnly").firstMatch
        XCTAssertTrue(filter.isEnabled)
        filter.tap()
        let filtered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "25 min"), object: day)
        XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 8), .completed)
        let results = app.descendants(matching: .any).matching(identifier: "history.entry")
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(day.label.contains("25 min"))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("archive\n")
        let summary = app.descendants(matching: .any)["history.matchSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results.firstMatch.label.contains("Revise the introduction"))
        photograph(app, "Search pickup notes")
        search.tap()
        search.buttons["Clear text"].tap()
        search.typeText("research\n")
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results.firstMatch.label.contains("Research"))
    }

    func testHistoryKeepsUnfinishedTypingWhileChoosingAnotherTab() throws {
        let id = UUID().uuidString
        let yesterday = Int(Date.now.addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[{"id":"\(id)","task":"Compare the letters",
        "startedAt":\(yesterday),"durationSeconds":600,"notes":"Use the early copy."}]}
        """
        let app = launch(backup: backup)
        let row = app.buttons.matching(identifier: "history.entry").firstMatch
        let field = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        app.tabBars.buttons["History"].tap()
        row.tap()
        field.tap()
        field.typeText(" Add the date.")
        let typed = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(typed.replacingOccurrences(of: " Add the date.", with: ""), "Use the early copy.")
        let today = app.tabBars.buttons["Today"]
        if !today.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.32))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.82))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        today.tap()
        XCTAssertTrue(today.isSelected)
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, typed)
        XCTAssertTrue(app.navigationBars["Session note"].buttons["Save"].exists)
        app.navigationBars["Session note"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        XCTAssertEqual(field.value as? String, "Use the early copy.")
    }

    func testInterruptedHistoryEditRestoresItsDraftAndBackKeepsTheSavedNote() throws {
        let id = UUID().uuidString
        let yesterday = Int(Date.now.addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[{"id":"\(id)","task":"Read the archives",
        "startedAt":\(yesterday),"durationSeconds":900,"notes":"Check the second letter."}]}
        """
        let app = launch(backup: backup)
        let row = app.descendants(matching: .any).matching(identifier: "history.entry").firstMatch
        let field = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        let save = app.navigationBars["Session note"].buttons["Save"]
        app.tabBars.buttons["History"].tap()
        row.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("\nRead its postscript.")
        let typed = try XCTUnwrap(field.value as? String)
        XCTAssertEqual(typed.replacingOccurrences(of: "\nRead its postscript.", with: ""), "Check the second letter.")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.terminate()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, typed)
        XCTAssertTrue(save.exists)
        app.navigationBars["Session note"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("Check the second letter."))
        XCTAssertFalse(row.label.contains("postscript"))
        row.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, "Check the second letter.")
        XCTAssertFalse(save.exists)
        field.tap()
        field.typeText(" File the original.")
        save.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains("File the original."))
    }

    func testSavedPickupNoteCanBeAddedFromHistoryAndReopened() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func stamp(_ daysAgo: Int, hour: Int) throws -> Int {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: today))
            let date = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 15, second: 0, of: day))
            return Int(date.timeIntervalSince1970 * 1_000)
        }
        let backup = """
        {"version":3,"dailyItems":[],"sessions":[
        {"id":"draft","task":"Revise the introduction","startedAt":\(try stamp(1, hour: 9)),"durationSeconds":1500},
        {"id":"reading","task":"Read the field notes","startedAt":\(try stamp(3, hour: 21)),"durationSeconds":2700,"notes":"Return to the last interview."},
        {"id":"outline","task":"Outline the first chapter","startedAt":\(try stamp(5, hour: 14)),"durationSeconds":1800}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        let entry = app.descendants(matching: .any).matching(identifier: "history.entry").firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        photograph(app, "Weekly focus history")
        entry.tap()
        let field = app.descendants(matching: .any).matching(identifier: "history.note").firstMatch
        let save = app.navigationBars["Session note"].buttons["Save"]
        XCTAssertFalse(save.exists)
        field.tap()
        field.typeText("Read the margin notes.")
        photograph(app, "Edit a saved pickup note")
        save.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("Read the margin notes."))

        let eveningEntry = app.descendants(matching: .any).matching(identifier: "history.entry")
            .matching(NSPredicate(format: "label CONTAINS %@", "Read the field notes")).firstMatch
        if !eveningEntry.isHittable { app.swipeUp() }
        // Use the empty trailing portion of the row, as a user can after closing the keyboard.
        let keyboardGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                      object: app.keyboards.firstMatch)
        wait(for: [keyboardGone], timeout: 5)
        eveningEntry.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Return to the last interview.")
        photograph(app, "Evening session note")

        app.terminate()
        app.launch()
        app.tabBars.buttons["History"].tap()
        entry.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Read the margin notes.")
        photograph(app, "Saved session note")

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        app.launch()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["history.week"].waitForExistence(timeout: 5))
        if !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if !field.isHittable { app.swipeUp() }
        XCTAssertTrue(field.isHittable)
        XCTAssertEqual(field.value as? String, "Read the margin notes.")
        photograph(app, "Session note with accessibility text")
    }

    func testResumeFromHistoryKeepsTheChosenNoteOnTheTimer() {
        let backup = """
        {"version":3,"dailyItems":[],"later":[{"id":"paper","title":"Revise the draft"}],"sessions":[
        {"id":"older","itemId":"paper","task":"Revise the draft","startedAt":1765011600000,"durationSeconds":600,"notes":"Check the first citation."},
        {"id":"newer","itemId":"paper","task":"Revise the draft","startedAt":1765015200000,"durationSeconds":900,"notes":"Read the new abstract."}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        let entry = app.descendants(matching: .any).matching(identifier: "history.entry")
            .matching(NSPredicate(format: "label CONTAINS %@", "Check the first citation.")).firstMatch
        entry.tap()
        app.buttons["Move to Today and resume"].tap()
        let pickup = app.buttons["session.pickup"]
        XCTAssertTrue(pickup.waitForExistence(timeout: 8))
        XCTAssertEqual(pickup.value as? String, "Check the first citation.")
        app.buttons["Pause"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 8))
        XCTAssertEqual(pickup.value as? String, "Check the first citation.")
    }

    func testResumeFromInsightsKeepsTheOlderSelectedPickup() {
        let recent = Int(Date().addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
        let older = recent - 86400000
        let backup = """
        {"version":3,"dailyItems":[],"later":[{"id":"paper","title":"Writing — Revise the draft"}],"sessions":[
        {"id":"older","itemId":"paper","task":"Writing — Revise the draft","startedAt":\(older),"durationSeconds":600,"notes":"Check the first citation."},
        {"id":"newer","itemId":"paper","task":"Writing — Revise the draft","startedAt":\(recent),"durationSeconds":900,"notes":"Read the new abstract."}]}
        """
        let app = launch(backup: backup)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let groups = app.buttons["insights.work"]
        for _ in 0..<3 where !groups.isHittable { app.swipeUp() }
        groups.tap()
        app.buttons["insights.group.id:paper"].tap()
        app.buttons["insights.session.older"].tap()
        let resume = app.buttons["Move to Today and resume"]
        for _ in 0..<3 where !resume.isHittable { app.swipeUp() }
        resume.tap()
        let pickup = app.buttons["session.pickup"]
        XCTAssertTrue(pickup.waitForExistence(timeout: 8))
        XCTAssertEqual(pickup.value as? String, "Check the first citation.")
        XCTAssertTrue(app.buttons["Pause"].exists)
    }

    func testScreenTimeCalculatesTheActualFocusDeadline() throws {
        let now = Date()
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        for name in [original.identifier, "Pacific/Honolulu", "Asia/Kathmandu", "Pacific/Kiritimati"] {
            NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: name))
            for duration: TimeInterval in [60, 25 * 60, 12 * 60 * 60] {
                let deadline = now.addingTimeInterval(duration)
                let window = try XCTUnwrap(FocusShieldWindow(deadline: deadline, at: now))
                let plan = try XCTUnwrap(window.registration(at: now), name)
                let interval = try XCTUnwrap(plan.schedule.nextInterval, name)
                XCTAssertGreaterThanOrEqual(interval.duration, 15 * 60, name)
                let release = plan.releasesAtStart ? interval.start : interval.end
                XCTAssertEqual(release.timeIntervalSince1970, deadline.timeIntervalSince1970, accuracy: 1, name)
            }
        }
    }

    func testAppBlockingIsOptionalBeforeAndDuringFocus() throws {
        let app = launch()
        app.buttons["App blocking"].tap()
        let settings = app.navigationBars["App blocking"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Allow Screen Time access"].exists || app.buttons["Choose apps"].exists)
        photograph(app, "Focus app blocking")
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
        settings.buttons["Done"].tap()
        app.tabBars.buttons["Focus"].tap()
        app.buttons["App blocking"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.buttons["Done"].tap()
        app.buttons["Choose a task"].tap()
        addTask("Read the next chapter", in: app)
        beginButton(in: app).tap()
        app.buttons["Session options"].tap()
        app.buttons["App blocking"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        app.buttons["Finish task"].tap()
        XCTAssertTrue(app.textFields["today.quickTitle"].waitForExistence(timeout: 5))
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "history.entry").count, 1)
    }

    func testPreviousOptInShowsThatFocusIsUnprotectedAndCanBeDisabled() {
        let app = launch(extraArguments: ["-deep.shieldEnabled", "YES"])
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Prepare the outline")
        app.buttons["Start focus, 25 minutes"].tap()
        let issue = app.buttons["focus.blockingIssue"]
        XCTAssertTrue(issue.waitForExistence(timeout: 5))
        XCTAssertTrue(issue.label.contains("Screen Time access") || issue.label.contains("Choose apps again"))
        issue.tap()
        let enabled = app.switches["Block during focus"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        enabled.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let turnedOff = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !enabled.exists || (enabled.value as? String) == "0"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [turnedOff], timeout: 5), .completed)
        app.navigationBars["App blocking"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertFalse(issue.exists)
    }

    func testScreenTimePermissionOutcomeKeepsTimerAvailable() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test exercises Screen Time on a disposable simulator.")
        #else
        let app = launch()
        app.buttons["App blocking"].tap()
        let allow = app.buttons["Allow Screen Time access"]
        if allow.exists {
            allow.tap()
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let decline = NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "Cancel", "Not Now"])
            let systemCancel = system.buttons.matching(decline).firstMatch
            let appCancel = app.buttons.matching(decline).firstMatch
            let message = app.staticTexts["blocking.message"]
            let picker = app.navigationBars["Choose apps"]
            let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                message.exists || picker.exists || systemCancel.exists || appCancel.exists
            }, object: nil)
            guard XCTWaiter.wait(for: [outcome], timeout: 15) == .completed else {
                photograph(app, "Unresolved Screen Time permission")
                XCTFail("Screen Time request produced no observable outcome.")
                return
            }
            if picker.exists {
                photograph(app, "System Screen Time picker")
                picker.buttons["Cancel"].tap()
            } else if message.exists {
                XCTAssertTrue(message.label.contains("Screen Time"))
                photograph(app, "Screen Time unavailable on simulator")
            } else {
                let cancel = systemCancel.exists ? systemCancel : appCancel
                cancel.tap()
                XCTAssertTrue(message.waitForExistence(timeout: 8))
                photograph(app, "Declined Screen Time access")
            }
        }
        app.navigationBars["App blocking"].buttons["Done"].tap()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Read chapter three")
        app.buttons["Start focus, 25 minutes"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        #endif
    }

    func testFirstLaunchStartsDirectlyFromToday() {
        let app = launch()
        let start = app.buttons["Start focus, 25 minutes"]
        let title = app.textFields["today.quickTitle"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(start.isEnabled)
        photograph(app, "First session setup")
        title.tap()
        title.typeText("Revise the introduction 45m")
        XCTAssertTrue(app.buttons["Start focus, 45 minutes"].waitForExistence(timeout: 5))
        app.buttons["session.duration"].tap()
        app.buttons["10 min"].tap()
        let shorter = app.buttons["Start focus, 10 minutes"]
        XCTAssertTrue(shorter.isEnabled)
        shorter.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Revise the introduction"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
    }

    func testTypedTargetStartsFromKeyboardWithTheDesktopSubject() {
        let app = launch()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Writing — First chapter 45m")
        XCTAssertTrue(app.buttons["Start focus, 45 minutes"].waitForExistence(timeout: 5))
        title.typeText("\n")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Writing — First chapter"].exists)
    }

    func testContinueFromYesterdayShowsNoteAndStartsOriginalTask() throws {
        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: Date.now))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: yesterday)
        let timestamp = Int(yesterday.timeIntervalSince1970 * 1000)
        let backup = """
        {"version":3,"dailyItems":[{"id":"essay","title":"Revise the introduction","day":"\(day)","targetMinutes":25}],
        "sessions":[{"id":"first-block","itemId":"essay","task":"Revise the introduction","startedAt":\(timestamp),
        "durationSeconds":1500,"notes":"Compare the two sources in paragraph three."}]}
        """
        let app = launch(backup: backup)
        let action = app.buttons["Continue, 25 minutes"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["today.heading"].label, "Revise the introduction")
        XCTAssertTrue(app.staticTexts["Compare the two sources in paragraph three."].exists)
        photograph(app, "Pick up where you left off")
        action.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Revise the introduction"].exists)
        let pickup = app.buttons["session.pickup"]
        XCTAssertEqual(pickup.value as? String, "Compare the two sources in paragraph three.")
        photograph(app, "Focus on one task")
        pickup.tap()
        XCTAssertTrue(app.staticTexts["Compare the two sources in paragraph three."].waitForExistence(timeout: 5))
        app.navigationBars["Task details"].buttons["Done"].tap()
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "review.nextStep").firstMatch
        note.tap()
        note.typeText("Check the citation for the second source.")
        photograph(app, "Leave yourself a next step")
        let save = app.buttons["Save for next time"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(beginButton(in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Check the citation for the second source."].exists)
        photograph(app, "Next step on Today")
    }

    func testClockFacePersistsWithoutChangingThePausedTimer() {
        let app = launch()
        addTask("Read the field notes", in: app)
        beginButton(in: app).tap()
        let digital = app.descendants(matching: .any)["session.countdown"]
        let dial = app.descendants(matching: .any)["session.clockFace"]
        XCTAssertTrue(digital.waitForExistence(timeout: 5))
        photograph(app, "Digital clock")

        func toggleFace() {
            app.buttons["Session options"].tap()
            let setting = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Clock face")).firstMatch
            XCTAssertTrue(setting.waitForExistence(timeout: 5))
            setting.tap()
        }

        toggleFace()
        XCTAssertTrue(dial.waitForExistence(timeout: 5))
        XCTAssertEqual(dial.label, "Time remaining")
        photograph(app, "Clock face")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        let remaining = dial.value as? String
        XCTAssertNotNil(remaining)
        toggleFace()
        XCTAssertTrue(digital.waitForExistence(timeout: 5))
        XCTAssertEqual(digital.value as? String, remaining)
        toggleFace()
        XCTAssertTrue(dial.waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"]
        app.launch()
        XCTAssertTrue(dial.waitForExistence(timeout: 5))
        XCTAssertEqual(dial.label, "Paused, time remaining")
        XCTAssertEqual(dial.value as? String, remaining)
        photograph(app, "Clock face with accessibility text")
        toggleFace()
        XCTAssertTrue(digital.waitForExistence(timeout: 5))
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
    }

    func testStartPauseReopenAndSave() {
        let app = launch()
        addTask("Read the field notes", in: app)
        addTask("Revise the introduction", in: app)
        XCTAssertTrue(app.staticTexts["today.heading"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["today.heading"].label, "Revise the introduction")
        let alternative = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Read the field notes")).firstMatch
        alternative.tap()
        XCTAssertEqual(app.staticTexts["today.heading"].label, "Read the field notes")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Revise the introduction")).firstMatch.tap()
        let begin = beginButton(in: app)
        XCTAssertTrue(begin.waitForExistence(timeout: 5))
        app.buttons["session.duration"].tap()
        app.buttons["10 min"].tap()
        XCTAssertTrue(begin.label.contains("10 minutes"))
        photograph(app, "Today")
        begin.tap()
        let options = app.buttons["Session options"]
        options.tap()
        XCTAssertTrue(app.buttons["Switch task"].exists)
        app.buttons["Switch task"].tap()
        XCTAssertTrue(app.navigationBars["Switch task"].waitForExistence(timeout: 5))
        app.navigationBars["Switch task"].buttons["Cancel"].tap()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.isHittable)
        XCTAssertGreaterThanOrEqual(pause.frame.height, 44)
        XCTAssertFalse(app.buttons["Finish session"].exists)
        let historyTab = app.tabBars.buttons["History"]
        XCTAssertFalse(historyTab.exists && historyTab.isHittable)
        app.buttons["Back to Today"].tap()
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 5))
        app.tabBars.buttons["History"].tap()
        app.open(URL(string: "deepfocus://focus")!)
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        photograph(app, "Running session")
        pause.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        photograph(app, "Restored paused session")
        app.buttons["Resume"].tap()
        options.tap()
        let finish = app.buttons["Finish session"]
        XCTAssertTrue(finish.isHittable)
        finish.tap()
        let save = app.buttons["Save for next time"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let noteField = app.descendants(matching: .any).matching(identifier: "review.nextStep").firstMatch
        let note = "Compare the two abstracts."
        noteField.tap()
        noteField.typeText(note)
        app.terminate()
        app.launch()
        XCTAssertTrue(noteField.waitForExistence(timeout: 8))
        XCTAssertEqual(noteField.value as? String, note)
        photograph(app, "Review session")
        save.tap()
        app.tabBars.buttons["History"].tap()
        let entries = app.descendants(matching: .any).matching(identifier: "history.entry")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "history.week").firstMatch.exists)
        XCTAssertEqual(entries.count, 1)
        XCTAssertTrue(entries.firstMatch.label.contains("Revise the introduction"))
        XCTAssertTrue(entries.firstMatch.label.contains(note))
        photograph(app, "Saved history")
        entries.firstMatch.tap()
        let intervals = app.descendants(matching: .any).matching(identifier: "Timer intervals").firstMatch
        for _ in 0..<3 where !intervals.isHittable { app.swipeUp() }
        XCTAssertTrue(intervals.waitForExistence(timeout: 5))
        intervals.tap()
        let recorded = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "history.interval."))
        XCTAssertEqual(recorded.count, 2)
        photograph(app, "Recorded running intervals")

    }

    func testCustomDurationAndChecklistDuringFocus() {
        let app = launch()
        addTask("Revise the draft 1h15", in: app, step: "Check the opening quote")
        XCTAssertTrue(beginButton(in: app).label.contains("75 minutes"))
        app.buttons["session.duration"].tap()
        app.buttons["Custom duration…"].tap()
        let minutes = app.textFields["custom.minutes"]
        XCTAssertFalse(app.buttons["Set"].isEnabled)
        minutes.tap()
        minutes.typeText("12")
        XCTAssertEqual(minutes.value as? String, "12")
        app.buttons["Set"].tap()
        let begin = beginButton(in: app)
        XCTAssertTrue(begin.label.contains("12 minutes"))
        begin.tap()
        app.buttons["Session options"].tap()
        app.buttons["Task details"].tap()
        let step = app.buttons["Check the opening quote"]
        XCTAssertEqual(step.value as? String, "Open")
        step.tap()
        XCTAssertEqual(step.value as? String, "Complete")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["session.pickup"].exists)
    }

    func testAccessibilitySizeKeepsTimerAndPauseReachable() throws {
        let app = launch(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"])
        addTask("Compare the field notes and revise the introduction", in: app)
        let begin = beginButton(in: app)
        if !begin.isHittable { app.swipeUp() }
        begin.tap()
        let timer = app.descendants(matching: .any)["session.countdown"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertEqual(timer.label, "Time remaining")
        photograph(app, "Focus with accessibility text")
        let pause = app.buttons["Pause"]
        if !pause.isHittable { app.swipeUp() }
        pause.tap()
        XCTAssertTrue(app.buttons["Resume"].exists)
        try app.performAccessibilityAudit(for: [.hitRegion, .textClipped, .sufficientElementDescription])
        let device = XCUIDevice.shared
        device.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "review.nextStep").firstMatch
        if !note.isHittable { app.swipeUp() }
        note.tap()
        note.typeText("Compare both abstracts.")
        let done = app.buttons["Done editing note"]
        if done.exists && done.isHittable { done.tap() }
        let save = app.buttons["Save for next time"]
        if !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.isHittable)
        photograph(app, "Save a pickup note in landscape with large text")
        save.tap()
        device.orientation = .portrait
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 6))
        let history = app.tabBars.buttons["History"]
        history.tap()
        // A tap during the rotation animation can land before the tab bar has settled.
        if !app.navigationBars["History"].waitForExistence(timeout: 2) { history.tap() }
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        let entry = app.descendants(matching: .any).matching(identifier: "history.entry").firstMatch
        if !entry.exists { app.swipeUp() }
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("Compare both abstracts."))
    }

    func testFullLengthBackgroundSession() throws {
        guard ProcessInfo.processInfo.environment["DEEP_LONG_FOCUS_TEST"] == "1" else {
            throw XCTSkip("Run explicitly to exercise a real 25-minute background interval.")
        }
        executionTimeAllowance = 35 * 60
        let app = launch()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Read the methods section")
        app.buttons["Start focus, 25 minutes"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        let settings = switchToSettings()

        let deadline = expectation(description: "An ordinary focus block elapses outside Deep")
        DispatchQueue.global().asyncAfter(deadline: .now() + 25 * 60 + 3) { deadline.fulfill() }
        wait(for: [deadline], timeout: 26 * 60)
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 5))
        app.activate()
        let save = app.buttons["Save for next time"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["25 min"].exists)
        photograph(app, "Twenty-five minutes after leaving Deep")
        save.tap()
        app.tabBars.buttons["History"].tap()
        let rows = app.descendants(matching: .any).matching(identifier: "history.entry")
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("Read the methods section"))
        app.terminate()
        app.launch()
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(rows.count, 1)
    }

    func testScheduleAndCancelPickupReminder() {
        let app = launch()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Write the introduction")
        app.buttons["Start focus, 25 minutes"].tap()
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let reminder = app.switches["review.pickupReminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 8))
        XCTAssertEqual(reminder.value as? String, "0")
        if !reminder.isHittable { app.swipeUp() }
        reminder.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let date = app.descendants(matching: .any).matching(identifier: "review.pickupDate").firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        let save = app.buttons["Save for next time"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: 8))
        app.tabBars.buttons["History"].tap()
        let entry = app.buttons["history.entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        let cancel = app.buttons["Cancel pickup reminder"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        if !cancel.isHittable { app.swipeUp() }
        photograph(app, "Scheduled pickup in History")
        cancel.tap()
        XCTAssertFalse(cancel.exists)
    }

    @MainActor
    func testWidgetLinkContinuesExactSavedEntryAndProtectsRunningSession() throws {
        let backup = """
        {"version":3,"dailyItems":[],"later":[{"id":"paper","title":"Draft the paper"},{"id":"plan","title":"Plan the sources"}],"sessions":[
        {"id":"older","itemId":"plan","task":"Plan the sources","startedAt":1765011600000,"durationSeconds":600,"notes":"Wrong session."},
        {"id":"chosen","itemId":"paper","task":"Draft the paper","startedAt":1765015200000,"durationSeconds":900,"notes":"Check the first citation."}]}
        """
        let installedJournal = ProcessInfo.processInfo.environment["DEEP_INSTALLED_WIDGET_JOURNAL"] == "1"
        let app = launch(backup: backup, installedJournal: installedJournal)
        app.tabBars.buttons["History"].tap()
        let seed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Check the first citation.")).firstMatch
        XCTAssertTrue(seed.waitForExistence(timeout: 5))
        let request = ProcessInfo.processInfo.environment["DEEP_WIDGET_REQUEST"].flatMap(UUID.init(uuidString:))
        func follow(_ address: String, suffix: String, button: String) throws {
            let url = try XCTUnwrap(URL(string: address))
            XCUIDevice.shared.press(.home)
            if let request {
                let marker = FileManager.default.temporaryDirectory.appendingPathComponent(request.uuidString + suffix)
                defer { try? FileManager.default.removeItem(at: marker) }
                try Data(url.absoluteString.utf8).write(to: marker, options: .atomic)
                waitForDeepLink(in: app, destination: app.buttons[button])
            } else {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                waitForDeepLink(in: app, destination: app.buttons[button])
            }
        }
        try follow("deepfocus://continue?entry=chosen", suffix: "", button: "Pause")
        XCTAssertEqual(app.buttons["session.pickup"].value as? String, "Check the first citation.")
        app.buttons["Pause"].tap()
        try follow("deepfocus://continue?entry=older", suffix: ".stale", button: "Resume")
        XCTAssertEqual(app.buttons["session.pickup"].value as? String, "Check the first citation.")
    }

    func testCompletionNotificationOpensReviewFromHistory() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test changes notification access on a disposable simulator.")
        #else
        let app = launch()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Review the appendix")
        app.buttons["session.duration"].tap()
        app.buttons["Custom duration…"].tap()
        let minutes = app.textFields["custom.minutes"]
        minutes.tap()
        minutes.typeText("1")
        app.buttons["Set"].tap()
        app.buttons["Start focus, 1 minute"].tap()
        app.buttons["Session options"].tap()
        app.descendants(matching: .any).matching(identifier: "Notify when finished").firstMatch.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        app.buttons["Back to Today"].tap()
        app.tabBars.buttons["History"].tap()
        let settings = switchToSettings()

        let banner = system.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Focus block complete")).firstMatch
        guard banner.waitForExistence(timeout: 85) else {
            photograph(system, "System notification state at the focus deadline")
            XCTFail("The simulator did not display the requested completion notification.")
            return
        }
        banner.tap()
        if !app.wait(for: .runningForeground, timeout: 4) {
            // An expiring banner can slide away during the tap. Open that same delivered
            // notification in Notification Center, as the user can after the banner is gone.
            let top = settings.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.005))
            let bottom = settings.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.85))
            top.press(forDuration: 0.1, thenDragTo: bottom)
            XCTAssertTrue(banner.waitForExistence(timeout: 8))
            banner.tap()
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["Save for next time"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Review the appendix"].exists)
        photograph(app, "Review opened from the completion alert")
        app.buttons["Finish task"].tap()
        #endif
    }

    func testTimerOpensReviewAtItsDeadline() {
        let app = launch()
        addTask("Read a page", in: app)
        app.buttons["session.duration"].tap()
        app.buttons["Custom duration…"].tap()
        let minutes = app.textFields["custom.minutes"]
        minutes.tap()
        minutes.typeText("1")
        app.buttons["Set"].tap()
        let begin = beginButton(in: app)
        XCTAssertEqual(begin.label, "Begin focus, 1 minute")
        begin.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Save for next time"].waitForExistence(timeout: 80))
        app.buttons["Keep going for 5 minutes"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        app.buttons["Pause"].tap()
        let timer = app.descendants(matching: .any)["session.countdown"]
        let oldValue = timer.value as? String
        app.buttons["Session options"].tap()
        app.buttons["Add 5 minutes"].tap()
        XCTAssertTrue(app.buttons["Resume"].exists)
        XCTAssertNotEqual(timer.value as? String, oldValue)
        let extendedValue = timer.value as? String
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        XCTAssertEqual(timer.value as? String, extendedValue)
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        app.buttons["Finish task"].tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "history.entry").count, 1)
    }
}
