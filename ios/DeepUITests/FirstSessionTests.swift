import DeviceActivity
import SwiftUI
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
    func testPrivateJournalControlsKeepEraseExplicit() throws {
        let fixture = """
        {"version":3,"dailyItems":[],"sessions":[{"id":"sample","task":"Private reading","startedAt":1765015200000,"durationSeconds":900,"notes":"Only in Deep."}]}
        """
        let app = launch(backup: fixture)
        let history = app.tabBars.buttons["History"]
        history.tap()
        if !app.navigationBars["History"].waitForExistence(timeout: 5) { history.tap() }
        let privacy = app.buttons["history.privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 12))
        privacy.tap()
        let export = app.buttons["privacy.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        photograph(app, "Data and privacy")
        let recovery = app.buttons["privacy.restore"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 5))
        recovery.tap()
        XCTAssertTrue(app.buttons["restore.choose"].waitForExistence(timeout: 8))
        photograph(app, "Restore from file")
        app.navigationBars["Restore from file"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(export.waitForExistence(timeout: 6))
        export.tap()
        XCTAssertTrue(app.buttons["export.json"].waitForExistence(timeout: 8))
        app.navigationBars["Export my data"].buttons["Done"].tap()
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        let erase = app.buttons["privacy.erase"]
        for _ in 0..<6 where !erase.isHittable { app.swipeUp() }
        XCTAssertTrue(erase.isHittable)
        erase.tap()
        let confirm = app.buttons["privacy.confirmErase"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        let cancel = app.buttons["privacy.cancelErase"]
        XCTAssertTrue(cancel.isHittable)
        photograph(app, "Confirm erasure")
        cancel.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        app.navigationBars["Data & privacy"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["history.entry"].firstMatch.waitForExistence(timeout: 8))
        privacy.tap()
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        for _ in 0..<6 where !erase.isHittable { app.swipeUp() }
        XCTAssertTrue(erase.isHittable)
        erase.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        if !confirm.isHittable { app.swipeUp() }
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Data & privacy"].waitForNonExistence(timeout: 10), app.debugDescription)
        let empty = app.descendants(matching: .any).matching(identifier: "history.empty").firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["history.entry"].firstMatch.exists)
        app.terminate()
        app.launch()
        history.tap()
        XCTAssertTrue(empty.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["history.entry"].firstMatch.exists)
    }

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

    private func waitForText(_ text: String, in field: XCUIElement) {
        // The accessibility tree can still expose a prefix immediately after typeText.
        let complete = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 25), .completed)
        XCTAssertEqual(field.value as? String, text)
    }

    private func addTask(_ title: String, in app: XCUIApplication, step: String? = nil) {
        app.buttons["Add a task"].tap()
        let field = app.textFields["What will you work on?"]
        field.tap()
        field.typeText(title)
        if let step {
            app.buttons["task.checklist"].tap()
            let steps = app.descendants(matching: .any).matching(identifier: "task.steps").firstMatch
            steps.tap()
            steps.typeText(step)
        }
        app.buttons["task.add"].tap()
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

    func testOpenExportInDeepThroughSystemDocumentMenu() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEEP_PICKER_FIXTURES"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.terminate()
        let exporter = XCUIApplication(bundleIdentifier: "org.example.DeepFixtures")
        func open(_ filename: String, _ receipt: String) {
            exporter.launch()
            let button = exporter.buttons["Open " + filename]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
            let receiver = XCUIApplication(bundleIdentifier: "com.example.DeepFocus")
            // A cold launch through the iOS 18 share sheet can take over a
            // minute. Send the document once. Tapping again while iOS is
            // delivering it can queue a second import for the next launch.
            let deep = exporter.cells.matching(NSPredicate(format: "identifier == %@ AND label IN %@",
                                                            "shareCell", ["Deep", "Open in Deep", "Copy to Deep"])).firstMatch
            let destination = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                receiver.state == .runningForeground ||
                    (exporter.state == .runningForeground && deep.exists && deep.isHittable)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [destination], timeout: 20), .completed, exporter.debugDescription)
            // iOS may remember the last destination and open it directly.
            if receiver.state != .runningForeground, exporter.state == .runningForeground, deep.isHittable {
                deep.tap()
            }
            XCTAssertTrue(receiver.wait(for: .runningForeground, timeout: 105),
                          "iOS did not open \(filename) in Deep. " + exporter.debugDescription)
            let alert = receiver.alerts["Deep"]
            XCTAssertTrue(alert.waitForExistence(timeout: 20), receiver.debugDescription)
            XCTAssertTrue(alert.staticTexts[receipt].exists, alert.debugDescription)
            alert.buttons["OK"].tap()
        }
        open("Deep-starter", "Added 1 focus session.")
        let row = app.buttons.matching(identifier: "history.entry").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let field = app.textViews["history.note"]
        field.tap()
        field.typeText("Check the appendix.")
        waitForText("Check the appendix.", in: field)
        app.navigationBars["Session note"].buttons["Save"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        app.terminate()
        open("Deep-archive", "Added 1 focus session. Updated desktop details for 1 saved session.")
        app.terminate()
        open("Deep-archive", "Your journal is up to date with this backup.")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("Check the appendix."))
    }

    func testPasteDesktopBackupsThenRepeatAfterRelaunch() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEEP_PICKER_FIXTURES"] == "1")
        let app = launch()
        let exporter = XCUIApplication(bundleIdentifier: "org.example.DeepFixtures")
        let history = app.tabBars.buttons["History"]
        history.tap()
        func paste(_ action: String, receipt: String) {
            exporter.launch()
            let copy = exporter.buttons[action]
            XCTAssertTrue(copy.waitForExistence(timeout: 10))
            copy.tap()
            let status = action == "Copy starter text" ? "Copied text" : "Copied 2 documents"
            XCTAssertTrue(exporter.staticTexts[status].waitForExistence(timeout: 8), exporter.debugDescription)
            app.activate()
            app.buttons["Import Deep backup"].tap()
            let button = app.buttons["Paste backup"]
            let enabled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                button.exists && button.isHittable && button.isEnabled
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 12), .completed, app.debugDescription)
            button.tap()
            let alert = app.alerts["Deep"]
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allow = system.alerts.containing(NSPredicate(format: "label CONTAINS %@", "Deep samples"))
                .buttons["Allow Paste"].firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
            XCTAssertTrue(alert.waitForExistence(timeout: 20), app.debugDescription + system.debugDescription)
            XCTAssertTrue(alert.staticTexts[receipt].exists, alert.debugDescription)
            alert.buttons["OK"].tap()
        }
        paste("Copy starter text", receipt: "Added 1 focus session.")
        let row = app.buttons.matching(identifier: "history.entry").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let field = app.textViews["history.note"]
        field.tap()
        field.typeText("Verify the source.")
        waitForText("Verify the source.", in: field)
        app.navigationBars["Session note"].buttons["Save"].tap()
        paste("Copy both backups", receipt: "Added 1 focus session. Updated desktop details for 1 saved session.")
        app.terminate()
        app.launch()
        history.tap()
        paste("Copy both backups", receipt: "Your journal is up to date with these backups.")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("Verify the source."))
    }

    func testImportFromFilesThenReopenOverlappingCopies() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEEP_PICKER_FIXTURES"] == "1")
        // Use Files' own local storage and export dialog. Documents in a
        // terminated fixture app can remain listed after becoming unavailable.
        let exporter = XCUIApplication(bundleIdentifier: "org.example.DeepFixtures")
        let batch = String(UUID().uuidString.prefix(5))
        let starter = batch + "-starter"
        let archive = batch + "-archive"
        exporter.launchEnvironment["DEEP_SAMPLE_BATCH"] = batch
        exporter.launch()
        exporter.buttons["Export samples"].tap()
        let save = exporter.navigationBars["FullDocumentManagerViewControllerNavigationBar"].buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 45), exporter.debugDescription)
        save.tap()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 30), .completed, exporter.debugDescription)
        exporter.terminate()

        let app = launch()
        let history = app.tabBars.buttons["History"]
        history.tap()

        func choose(_ first: String, both: Bool = false, receipt: String) {
            app.buttons["Import Deep backup"].tap()
            let files = app.buttons["Choose files"]
            XCTAssertTrue(files.waitForExistence(timeout: 8), app.debugDescription)
            files.tap()
            let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
            XCTAssertTrue(picker.waitForExistence(timeout: 40))
            func cell(_ name: String) -> XCUIElement {
                app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] %@", name)).firstMatch
            }
            let location = app.cells["DOC.sidebar.item.On My iPhone"]
            let downloads = cell("Downloads")
            let file = cell(first)
            for _ in 0..<8 {
                if file.exists && file.isHittable && cell(archive).exists && cell(starter).exists { break }
                if location.exists && location.isHittable { location.tap() }
                else if downloads.exists && downloads.isHittable { downloads.tap() }
                else if picker.buttons["On My iPhone"].exists { picker.buttons["On My iPhone"].tap() }
                else if picker.buttons["Browse"].exists { picker.buttons["Browse"].tap() }
                else if app.tabBars.buttons["Browse"].exists { app.tabBars.buttons["Browse"].tap() }
                _ = file.waitForExistence(timeout: 2)
            }
            XCTAssertTrue(file.waitForExistence(timeout: 10), app.debugDescription)
            // On compact devices Select All appears only after the first selection.
            // Choose the named files individually, even if Files opens in Recents.
            func select(_ name: String) {
                let title = cell(name).staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", name)).firstMatch
                XCTAssertTrue(title.waitForExistence(timeout: 6))
                title.tap()
                let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    cell(name).isSelected
                }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 8), .completed)
            }
            select(first)
            if both { select(archive) }
            let open = picker.buttons["Open"]
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                open.exists && open.isEnabled && open.isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
            open.tap()
            let alert = app.alerts["Deep"]
            // Files can leave the Open button on screen after its toolbar transitions.
            // Reconfirm only a still-selected file, never repeat an import.
            if !alert.waitForExistence(timeout: 5), picker.exists, open.exists,
               open.isEnabled, open.isHittable, file.isSelected {
                open.tap()
            }
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: picker)
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed, "Files did not close. " + app.debugDescription)
            XCTAssertTrue(alert.waitForExistence(timeout: 25), app.debugDescription)
            XCTAssertTrue(alert.staticTexts[receipt].exists, alert.debugDescription)
            alert.buttons["OK"].tap()
        }

        choose(archive, receipt: "Added 2 focus sessions.")
        app.terminate()
        app.launch()
        history.tap()
        choose(archive, receipt: "Your journal is up to date with this backup.")

        app.terminate()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launch()
        history.tap()
        choose(starter, receipt: "Added 1 focus session.")
        let row = app.buttons.matching(identifier: "history.entry").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let note = app.textViews["history.note"]
        note.tap()
        note.typeText("Check the appendix.")
        waitForText("Check the appendix.", in: note)
        app.navigationBars["Session note"].buttons["Save"].tap()
        choose(starter, both: true, receipt: "Added 1 focus session. Updated desktop details for 1 saved session.")
        app.terminate()
        app.launch()
        history.tap()
        choose(starter, both: true, receipt: "Your journal is up to date with these backups.")
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("Check the appendix."))
    }

    func testSwipeNavigationAndActiveTaskDeletion() {
        let app = launch()
        let start = app.buttons["Free focus, 25 minutes"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        // Stay clear of the system back gesture and start within the timer.
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.5))
        middle.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5)))
        let plan = app.buttons["Plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 8), app.debugDescription)
        plan.tap()
        let row = app.staticTexts["Free focus"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
        // Use the row width even when the title is very short.
        let startPoint = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let offset = app.frame.width * 0.7 - row.frame.midX
        startPoint.withOffset(CGVector(dx: offset, dy: 0)).press(forDuration: 0.05,
            thenDragTo: startPoint.withOffset(CGVector(dx: offset - app.frame.width * 0.45, dy: 0)))
        let deletion = app.buttons["Delete"].firstMatch
        XCTAssertTrue(deletion.waitForExistence(timeout: 6), app.debugDescription)
        deletion.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.buttons["Stop and delete"].waitForExistence(timeout: 6))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        app.buttons["Move Free focus"].tap()
        app.buttons["Delete task"].tap()
        let confirm = alert.buttons["Stop and delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        confirm.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), app.debugDescription)
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Return to focus"].exists)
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
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 12))
        history.tap()
        if !app.navigationBars["History"].waitForExistence(timeout: 5) { history.tap() }
        XCTAssertTrue(app.buttons["history.insights"].waitForExistence(timeout: 20), app.debugDescription)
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
        // The added subject rows put Session details just below the fold
        // on compact screens. A full swipe can skip the entire section.
        func scrollDetails(towardTop: Bool) {
            let start: CGFloat = towardTop ? 0.49 : 0.74
            let end: CGFloat = towardTop ? 0.74 : 0.49
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: start))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: end))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        for _ in 0..<4 where !measures.exists || !measures.isHittable {
            scrollDetails(towardTop: false)
        }
        XCTAssertTrue(measures.exists && measures.isHittable)
        measures.tap()
        XCTAssertEqual(measures.value as? String, "Expanded")
        let target = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Ran to target")).firstMatch
        // This row displays a value. Test visibility without requiring a tap target.
        let viewport = app.frame.insetBy(dx: 0, dy: app.frame.height * 0.16)
        func targetVisible() -> Bool {
            guard target.exists else { return false }
            let frame = target.frame
            return !frame.isEmpty && viewport.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
        for _ in 0..<4 where !targetVisible() {
            scrollDetails(towardTop: false)
        }
        XCTAssertTrue(targetVisible())
        photograph(app, "Session measures and targets")
        for _ in 0..<4 where !measures.exists || !measures.isHittable {
            scrollDetails(towardTop: true)
        }
        XCTAssertTrue(measures.exists && measures.isHittable)
        measures.tap()
        XCTAssertEqual(measures.value as? String, "Collapsed")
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
        XCTAssertTrue(writing.waitForExistence(timeout: 8))
        if !writing.isHittable { app.swipeUp() }
        writing.tap()
        XCTAssertTrue(app.buttons["insights.session.a"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        if !grouping.buttons["Task"].isHittable { app.swipeDown() }
        grouping.buttons["Task"].tap()
        let chapter = app.buttons["insights.group.id:chapter"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        photograph(app, "Time by task")
        chapter.tap()
        app.buttons["insights.session.a"].tap()
        let note = app.textViews["history.note"].firstMatch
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
        waitForText("Check the appendix.", in: note)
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

    func testExportJournalAndPreviewPrivateFocusCard() throws {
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
        let history = app.tabBars.buttons["History"]
        history.tap()
        if !app.navigationBars["History"].waitForExistence(timeout: 5) { history.tap() }
        let insights = app.buttons["history.insights"]
        XCTAssertTrue(insights.waitForExistence(timeout: 20), app.debugDescription)
        insights.tap()
        let share = app.buttons["insights.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        share.tap()
        let json = app.buttons["export.json"]
        let csv = app.buttons["export.csv"]
        XCTAssertTrue(json.waitForExistence(timeout: 12))
        XCTAssertTrue(csv.isEnabled)
        photograph(app, "Export my data")
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["DEEP_TEST_FILES_EXPORT"] == "1" {
            for (format, button) in [("JSON", json), ("CSV", csv)] {
                button.tap()
                let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
                // SwiftUI exports a temporary document. Files calls this Move on iOS 18.
                let save = picker.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move", "Export", "Copy", "Done"])).firstMatch
                XCTAssertTrue(save.waitForExistence(timeout: 45), app.debugDescription)
                photograph(app, "Save \(format) in Files")
                save.tap()
                let replace = app.alerts.buttons["Replace"]
                if replace.waitForExistence(timeout: 2) { replace.tap() }
                let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: picker)
                XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 25), .completed, app.debugDescription)
                XCTAssertTrue(json.waitForExistence(timeout: 12))
            }
        }
        #endif
        app.buttons["export.card"].tap()
        let preview = app.descendants(matching: .any).matching(identifier: "insights.card.preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(preview.label.contains("Sessions · 5"))
        XCTAssertFalse(preview.label.localizedCaseInsensitiveContains("Private"))
        let image = app.buttons["insights.card.share"]
        XCTAssertTrue(image.exists)
        XCTAssertFalse(app.buttons["insights.text.share"].exists)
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
        XCTAssertTrue(json.waitForExistence(timeout: 8))
        app.navigationBars["Export my data"].buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 8))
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
        let note = app.textViews["history.note"].firstMatch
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
        let note = app.textViews["history.note"].firstMatch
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
        let note = app.textViews["history.note"].firstMatch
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
        let note = app.textViews["history.note"].firstMatch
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
        let card = app.buttons["export.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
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
        wait(for: [keyboardGone], timeout: 25)
        // A row half behind the tab bar counts as hittable, but its middle isn't.
        if eveningEntry.frame.midY >= app.tabBars.firstMatch.frame.minY { app.swipeUp() }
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

    func testTodayOffersOptionalConnectionsBeforeFirstSession() {
        let app = launch()
        let connections = app.buttons["today.connections"]
        XCTAssertTrue(connections.waitForExistence(timeout: 8))
        if !connections.isHittable { app.swipeUp() }
        connections.tap()
        XCTAssertTrue(app.buttons["Connect Calendar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Choose a list"].exists)
        let toggle = app.switches["Notify when finished"]
        if !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists)
        app.navigationBars["Connections"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Free focus, 25 minutes"].waitForExistence(timeout: 5))
    }

    func testFreshInstallOffersToBringBackAJournal() {
        let app = launch()
        let returning = app.buttons["today.returning"]
        for _ in 0..<3 where !(returning.exists && returning.isHittable) { app.swipeUp() }
        XCTAssertTrue(returning.waitForExistence(timeout: 8))
        returning.tap()
        XCTAssertTrue(app.navigationBars["Bring back your journal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["returning.choose"].isEnabled)
        app.navigationBars["Bring back your journal"].buttons.element(boundBy: 0).tap()

        // Once there's something in the journal, the offer gives way.
        let title = app.textFields["today.quickTitle"]
        for _ in 0..<3 where !(title.exists && title.isHittable) { app.swipeDown() }
        title.tap()
        title.typeText("Read chapter three")
        app.buttons["Start focus, 25 minutes"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        // The focus screen hides the tab bar; finishing returns to Today.
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let finish = app.buttons["Finish task"]
        XCTAssertTrue(finish.waitForExistence(timeout: 8))
        for _ in 0..<3 where !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(app.textFields["today.quickTitle"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["today.returning"].waitForExistence(timeout: 2))
    }

    func testQuickTitleSurvivesBackgroundAndRelaunch() {
        let app = launch()
        let title = app.textFields["today.quickTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        title.typeText("Read chapter 15m")
        waitForText("Read chapter 15m", in: title)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.terminate()
        app.launch()
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        waitForText("Read chapter 15m", in: title)
        XCTAssertTrue(app.buttons["Start focus, 15 minutes"].exists)
    }

    func testFirstLaunchStartsDirectlyFromToday() {
        let app = launch()
        let start = app.buttons["Free focus, 25 minutes"]
        let title = app.textFields["today.quickTitle"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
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
        waitForText("Check the citation for the second source.", in: note)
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
        let timing = app.staticTexts["session.timing"]
        XCTAssertTrue(timing.waitForExistence(timeout: 6))
        XCTAssertTrue(timing.label.contains("Ends"))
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
        XCTAssertTrue(timing.label.contains("Paused"))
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
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "session.clockFace").count, 1)
        XCTAssertEqual(dial.label, "Paused, time remaining")
        XCTAssertEqual(dial.value as? String, remaining)
        photograph(app, "Clock face with accessibility text")
        toggleFace()
        XCTAssertTrue(digital.waitForExistence(timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "session.countdown").count, 1)
        XCTAssertEqual(digital.value as? String, remaining)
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
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.isHittable)
        XCTAssertTrue(app.frame.contains(pause.frame))
        XCTAssertGreaterThanOrEqual(pause.frame.height, 44)
        XCTAssertLessThan(timer.frame.maxY, pause.frame.minY)
        XCTAssertLessThan(timer.frame.width, app.frame.width * 0.6)
        let actionY = pause.frame.midY
        photograph(app, "Focus with accessibility text")
        pause.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertTrue(resume.isHittable)
        XCTAssertEqual(resume.frame.midY, actionY, accuracy: 2)
        XCTAssertEqual(timer.label, "Paused, time remaining")
        photograph(app, "Paused with accessibility text")
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(timer.label, "Time remaining")
        pause.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: [.hitRegion, .textClipped, .sufficientElementDescription])
        let device = XCUIDevice.shared
        device.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let note = app.descendants(matching: .any).matching(identifier: "review.nextStep").firstMatch
        let shortcut = app.buttons["review.showNextStep"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 8), app.debugDescription)
        shortcut.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(note.isHittable, app.debugDescription)
        note.tap()
        note.typeText("Compare both abstracts.")
        let done = app.buttons["Done editing note"]
        if done.exists && done.isHittable { done.tap() }
        let save = app.navigationBars.buttons["Save for next time"]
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
        // SpringBoard can finish the handoff after the tap returns. Only pull down
        // Notification Center if the banner expired and Settings is still in front.
        if !app.wait(for: .runningForeground, timeout: 15), settings.state == .runningForeground {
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
        // On the compact iPhone the review form runs past the screen, and its
        // last row isn't created until it scrolls into view.
        let finish = app.buttons["Finish task"]
        for _ in 0..<3 where !(finish.exists && finish.isHittable) { app.swipeUp() }
        finish.tap()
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

final class FocusAnalyticsTests: XCTestCase {
    func testDailySummaryLevelsAndChallenges() throws {
        continueAfterFailure = false
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let tasks: [[String: Any]] = [
            ["id": "essay", "title": "Study — Revise the introduction", "day": formatter.string(from: now), "targetMinutes": 45],
            ["id": "proposal", "title": "Work — Review outline", "day": formatter.string(from: now), "targetMinutes": 15]
        ]
        var entries: [[String: Any]] = []
        let subjects = ["Study", "Work", "Guitar"]
        for day in 1...15 {
            let start = try XCTUnwrap(calendar.date(byAdding: .day, value: -day, to: today))
            for slot in 0..<3 {
                let date = try XCTUnwrap(calendar.date(bySettingHour: [9, 14, 19][slot], minute: 0, second: 0, of: start))
                let topic = (slot + day) % 3
                var entry: [String: Any] = [
                    "id": "daily-\(day)-\(slot)", "task": ["Revise the introduction", "Review outline", "Practice scales"][topic],
                    "startedAt": Int(date.timeIntervalSince1970 * 1000), "durationSeconds": [2100, 1500, 900][topic],
                    "subject": subjects[topic], "interruptions": slot
                ]
                if topic == 0 {
                    entry["itemId"] = "essay"
                    if day == 1 { entry["notes"] = "Compare the two sources in paragraph three." }
                }
                entries.append(entry)
            }
        }
        let backup = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": tasks, "sessions": entries] as [String: Any])
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = try XCTUnwrap(String(data: backup, encoding: .utf8))
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let link = app.buttons["today.growth"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Compare the two sources in paragraph three."].exists)
        captureScreen("Daily welcome", in: app)
        if !link.isHittable { app.swipeUp() }
        link.tap()
        let study = app.descendants(matching: .any).matching(identifier: "growth.subject.study").firstMatch
        let total = app.staticTexts["growth.total"]
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        let breakdown = app.staticTexts["growth.breakdown"]
        XCTAssertTrue(breakdown.waitForExistence(timeout: 5))
        for subject in subjects {
            XCTAssertTrue(breakdown.label.contains("\(subject), 15 sessions"))
        }
        captureScreen("My growth", in: app)
        if !study.exists || !study.isHittable { app.swipeUp() }
        XCTAssertTrue(study.waitForExistence(timeout: 12))
        study.tap()
        captureScreen("Study sessions", in: app)
        let badge = app.descendants(matching: .any).matching(identifier: "growth.badge.dedicated").firstMatch
        for _ in 0..<3 where !badge.isHittable { app.swipeUp() }
        XCTAssertTrue(badge.exists)
        captureScreen("Three challenges", in: app)
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let insights = app.buttons["insights.growth"]
        XCTAssertTrue(insights.waitForExistence(timeout: 8))
        if !insights.isHittable { app.swipeUp() }
        insights.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        if !study.exists { app.swipeUp() }
        XCTAssertTrue(study.waitForExistence(timeout: 12))
    }

    func testSubjectChartSelectionAndPalettes() throws {
        continueAfterFailure = false
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var sessions = [[String: Any]]()
        let minutes = [[55, 45, 15], [35, 40, 0], [70, 50, 30], [45, 0, 15],
                       [65, 75, 30], [50, 0, 55], [30, 0, 45]]
        for day in minutes.indices {
            let start = try XCTUnwrap(calendar.date(byAdding: .day, value: day - 6, to: today))
            for index in minutes[day].indices where minutes[day][index] > 0 {
                let date = start.addingTimeInterval(Double(600 + index * 5400))
                sessions.append(["id": "chart-\(day)-\(index)", "task": ["Review", "Draft", "Practice"][index],
                                 "subject": ["Study", "Work", "Guitar"][index],
                                 "startedAt": Int(min(date, .now).timeIntervalSince1970 * 1000),
                                 "durationSeconds": minutes[day][index] * 60])
            }
        }
        let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -10, to: today))
        sessions.append(["id": "previous", "task": "Study", "subject": "Study",
                         "startedAt": Int(earlier.timeIntervalSince1970 * 1000), "durationSeconds": 600])
        let backup = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": [], "sessions": sessions] as [String: Any])
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = try XCTUnwrap(String(data: backup, encoding: .utf8))
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let link = app.buttons["insights.subjects"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        let picker = app.buttons["subjects.palette"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        captureScreen("Chart overview", in: app)
        for name in ["Moorland", "Sierra", "Glacier", "Alpenglow"] {
            picker.press(forDuration: 0.15)
            let choice = app.buttons["subjects.palette." + name]
            XCTAssertTrue(choice.waitForExistence(timeout: 8))
            if name == "Moorland" { captureScreen("Chart palettes", in: app) }
            choice.press(forDuration: 0.15)
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", name), object: picker)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
            captureScreen("Chart " + name, in: app)
        }
        let chart = app.descendants(matching: .any).matching(identifier: "subjects.chart").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.55)).tap()
        let clear = app.buttons["subjects.clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        captureScreen("Chart day", in: app)
        clear.tap()
        app.buttons["subjects.previous"].tap()
        let next = app.buttons["subjects.next"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: next)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        next.tap()
        let study = app.buttons["subjects.filter.subject:study"]
        XCTAssertTrue(study.waitForExistence(timeout: 8))
        if !study.isHittable { app.swipeUp() }
        study.tap()
        let caption = app.staticTexts["subjects.caption"]
        let filtered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "Study"), object: caption)
        XCTAssertEqual(XCTWaiter.wait(for: [filtered], timeout: 5), .completed)
        captureScreen("Chart filtered", in: app)
    }

    func testReuseSubjectAndInspectTimeAcrossTasks() throws {
        continueAfterFailure = false
        let today = Calendar.current.startOfDay(for: Date())
        func stamp(_ day: Int, _ hour: Int) -> Int {
            Int(today.addingTimeInterval(Double(hour - 24 * day) * 3600).timeIntervalSince1970 * 1000)
        }
        let backup = """
        {"version":3,"dailyItems":[],"later":[{"id":"run","title":"Running — Plan a route","targetMinutes":30}],"sessions":[
        {"id":"chords","itemId":"chord","task":"Chord changes","subject":"Guitar","startedAt":\(stamp(1, 17)),"durationSeconds":2700},
        {"id":"lab","task":"Review lab notes","subject":"Study","startedAt":\(stamp(1, 10)),"durationSeconds":5400},
        {"id":"solo","itemId":"song","task":"Learn the solo","subject":"Guitar","startedAt":\(stamp(2, 18)),"durationSeconds":3600},
        {"id":"report","task":"Write the brief","subject":"Work","startedAt":\(stamp(2, 12)),"durationSeconds":4500},
        {"id":"book","task":"Read chapter three","subject":"Study","startedAt":\(stamp(3, 9)),"durationSeconds":3600},
        {"id":"older","task":"Sight reading","subject":"Guitar","startedAt":\(stamp(20, 16)),"durationSeconds":1800}]}
        """
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = backup
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Add a task"].tap()
        let title = app.textFields["What will you work on?"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        title.typeText("Practice scales")
        let subjects = app.buttons["task.chooseSubject"]
        XCTAssertTrue(subjects.waitForExistence(timeout: 6))
        subjects.tap()
        let guitar = app.buttons["subject.choice.guitar"]
        XCTAssertTrue(guitar.waitForExistence(timeout: 8))
        captureScreen("Subject groups", in: app)
        guitar.tap()
        XCTAssertTrue(subjects.waitForExistence(timeout: 6))
        XCTAssertTrue(subjects.label.contains("Guitar"))
        app.buttons["task.add"].tap()
        let heading = app.staticTexts["today.heading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        XCTAssertEqual(heading.label, "Guitar — Practice scales")
        app.tabBars.buttons["History"].tap()
        app.buttons["history.insights"].tap()
        let breakdown = app.buttons["insights.subjects"]
        XCTAssertTrue(app.buttons["insights.growth"].waitForExistence(timeout: 8))
        for _ in 0..<3 where !breakdown.isHittable { app.swipeUp() }
        XCTAssertTrue(breakdown.isHittable)
        breakdown.tap()
        let group = app.buttons["insights.group.subject:guitar"]
        XCTAssertTrue(group.waitForExistence(timeout: 8))
        captureScreen("Time by subject", in: app)
        if !group.isHittable { app.swipeUp() }
        group.tap()
        XCTAssertTrue(app.buttons["insights.session.chords"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["insights.session.solo"].exists)
        XCTAssertFalse(app.buttons["insights.session.older"].exists)
        captureScreen("Guitar sessions", in: app)
    }

    func testNewTaskStartsFromGoOrWithoutAName() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.textFields["today.quickTitle"].waitForExistence(timeout: 8))
        captureScreen("Today before starting", in: app)
        app.buttons["Add a task"].tap()
        let field = app.textFields["What will you work on?"]
        field.tap()
        field.typeText("Read chapter two #Study 15m\n")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Study — Read chapter two"].exists)
        app.terminate()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launch()
        app.buttons["Add a task"].tap()
        let start = app.buttons["task.addAndBegin"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertEqual(start.label, "Free focus")
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Free focus"].exists)
    }

    func testDailyTaskSizeAndSubjectStartTogether() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Add a task"].tap()
        let name = app.textFields["What will you work on?"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        // The editor already focuses the title. Tapping it again brings up AutoFill.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        let dial = app.descendants(matching: .any).matching(identifier: "task.dial").firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout: 5))
        XCTAssertTrue(dial.isHittable)
        let start = app.buttons["task.addAndBegin"]
        XCTAssertLessThanOrEqual(dial.frame.maxY, start.frame.minY)
        captureScreen("New task", in: app)
        let initial = dial.value as? String
        let left = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.28))
        let right = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.28))
        left.press(forDuration: 0.1, thenDragTo: right)
        XCTAssertNotNil(initial)
        XCTAssertNotEqual(dial.value as? String, initial)
        dial.tap()
        let minutes = app.textFields["custom.minutes"]
        XCTAssertTrue(minutes.waitForExistence(timeout: 5))
        minutes.tap()
        minutes.typeText("15")
        app.buttons["Set"].tap()
        XCTAssertTrue(dial.waitForExistence(timeout: 6))
        XCTAssertEqual(dial.value as? String, "15 minutes")
        name.tap()
        name.typeText("Practice scales")
        let subject = app.textFields["task.subject"]
        subject.tap()
        subject.typeText("Guitar")
        XCTAssertLessThanOrEqual(dial.frame.maxY, start.frame.minY)
        XCTAssertTrue(start.isHittable)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            XCTAssertLessThanOrEqual(start.frame.maxY, keyboard.frame.minY + 1)
        }
        captureScreen("Size a task", in: app)
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Guitar — Practice scales"].exists)
        captureScreen("Guitar practice", in: app)
    }

    /// Exercise the same SwiftUI content used by the widget extension. These are
    /// layout previews, not screenshots of a paired Watch or of system chrome.
    @MainActor
    func testTimerDisplayLayouts() throws {
        let now = Date()
        let task = "Review field notes"
        let states: [(String, PickupWidgetState)] = [
            ("Running", .running(title: task, until: now.addingTimeInterval(1065), targetSeconds: 1500)),
            ("Paused", .paused(title: task, seconds: 1065, targetSeconds: 1500)),
            ("Finished", .review(title: task)),
            ("Long", .paused(title: "Compare the field notes and revise the introduction",
                             seconds: 3725, targetSeconds: 7200)),
            ("Idle", .empty)
        ]
        let layouts: [(String, FocusDisplay.Layout, CGFloat, CGFloat, CGFloat)] = [
            ("Lock Screen", .lockScreen, 352, 112, 0),
            ("StandBy", .tile, 158, 158, 12),
            ("Smart Stack", .compact, 170, 66, 7),
            ("Full screen", .fullScreen, 370, 114, 0)
        ]
        for (name, layout, width, height, margin) in layouts {
            for (phase, state) in states {
                let banner = layout == .lockScreen || layout == .fullScreen
                let preview = FocusDisplay(state: state, layout: layout, snapshotDate: now)
                    .padding(margin)
                    .frame(width: width, height: banner ? nil : height)
                    .background(layout == .tile ? Color.black : FocusDisplay.sky)
                    .environment(\.colorScheme, .dark)
                    .environment(\.locale, Locale(identifier: "en_US"))
                // A detached hosting controller can have a correctly sized but
                // empty layer tree. Render the frozen SwiftUI view directly.
                let renderer = ImageRenderer(content: preview)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, width, accuracy: 1)
                XCTAssertGreaterThan(image.size.height, 44)
                XCTAssertLessThanOrEqual(image.size.height, 160)
                if !banner { XCTAssertEqual(image.size.height, height, accuracy: 1) }

                let bitmap = try XCTUnwrap(image.cgImage)
                let sample = try XCTUnwrap(CGContext(
                    data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 128,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
                ))
                sample.clear(CGRect(x: 0, y: 0, width: 128, height: 64))
                sample.draw(bitmap, in: CGRect(x: 0, y: 0, width: 128, height: 64))
                let pixels = try XCTUnwrap(sample.data).assumingMemoryBound(to: UInt8.self)
                let tones = UnsafeBufferPointer(start: pixels, count: 128 * 64)
                XCTAssertTrue(tones.contains { $0 > 160 } && tones.contains { $0 < 80 },
                              "Blank timer preview: \(name) \(phase)")
                let capture = XCTAttachment(image: image)
                capture.name = name + " " + phase
                capture.lifetime = .keepAlways
                add(capture)
            }
        }
    }

    @MainActor
    func testStartFocusTileLayout() throws {
        let preview = StartFocusTile()
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: 158, height: 158)
            .background { DisplayRidge() }
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: preview)
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size.width, 158, accuracy: 1)
        XCTAssertEqual(image.size.height, 158, accuracy: 1)
        let capture = XCTAttachment(image: image)
        capture.name = "Start Focus tile"
        capture.lifetime = .keepAlways
        add(capture)
    }

    func testFocusReadoutLeavesSpaceForTheTask() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let task = "Compare the field notes and revise the introduction"
        let title = app.textFields["today.quickTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        title.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        title.typeText(task)
        let entered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", task), object: title)
        XCTAssertEqual(XCTWaiter.wait(for: [entered], timeout: 15), .completed)
        title.typeText("\n")

        let timer = app.descendants(matching: .any)["session.countdown"]
        XCTAssertTrue(timer.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[task].isHittable)
        XCTAssertLessThan(timer.frame.width, app.frame.width * 0.55)
        let status = app.staticTexts["session.timing"]
        XCTAssertTrue(status.label.hasPrefix("Ends"))
        XCTAssertFalse(status.label.contains("%"))
        let pause = app.buttons["Pause"]
        let frame = pause.frame
        XCTAssertGreaterThanOrEqual(frame.height, 44)
        XCTAssertTrue(app.frame.contains(frame))
        captureScreen("Quiet focus", in: app)
        pause.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Paused")
        XCTAssertEqual(resume.frame.midY, frame.midY, accuracy: 2)
        XCTAssertEqual(resume.frame.width, frame.width, accuracy: 2)
        captureScreen("Quiet pause", in: app)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
    }

    func testStartWithoutTypingAndFinishTask() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let start = app.buttons["Free focus, 25 minutes"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        captureScreen("One tap start", in: app)
        let ready = ProcessInfo.processInfo.systemUptime
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        print("Deep ready-to-timer seconds", ProcessInfo.processInfo.systemUptime - ready)
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let finish = app.buttons["Finish task"]
        if !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.buttons["history.insights"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "history.entry").count, 1)
    }

    func testReviewSetsTomorrowAndSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Revise the introduction")
        app.buttons["Start focus, 25 minutes"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let schedule = app.switches["review.firstTomorrow"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 8))
        XCTAssertEqual(schedule.value as? String, "0")
        if !schedule.isHittable { app.swipeUp() }
        schedule.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(schedule.value as? String, "1")
        XCTAssertEqual(app.switches["review.pickupReminder"].value as? String, "0")
        app.terminate()
        app.launch()
        XCTAssertTrue(schedule.waitForExistence(timeout: 8))
        XCTAssertEqual(schedule.value as? String, "1")
        XCTAssertEqual(app.switches["review.pickupReminder"].value as? String, "0")
        if !schedule.isHittable { app.swipeUp() }
        captureScreen("Tomorrow in review", in: app)
        let note = app.descendants(matching: .any).matching(identifier: "review.nextStep").firstMatch
        note.tap()
        note.typeText("Check the second source.")
        app.buttons["Save for next time"].tap()
        let tomorrow = app.buttons["today.tomorrow"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 8))
        XCTAssertTrue(tomorrow.label.contains("Revise the introduction"), tomorrow.label)
        captureScreen("Today with tomorrow planned", in: app)
        tomorrow.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Tomorrow"].isSelected)
        XCTAssertTrue(app.staticTexts["Revise the introduction"].waitForExistence(timeout: 8))
        captureScreen("Tomorrow in Plan", in: app)
        app.buttons["Move Revise the introduction"].tap()
        app.buttons["Move to Today"].tap()
        app.segmentedControls.buttons["Today"].tap()
        app.buttons["Start Revise the introduction"].tap()
        let pickup = app.buttons["session.pickup"]
        XCTAssertTrue(pickup.waitForExistence(timeout: 8))
        XCTAssertEqual(pickup.value as? String, "Check the second source.")
    }

    private func captureScreen(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testFocusWindowComparisonAndTrialSurviveRelaunch() throws {
        continueAfterFailure = false
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var sessions: [[String: Any]] = []
        for day in 1...13 {
            let start = try XCTUnwrap(calendar.date(byAdding: .day, value: -day, to: today))
            let times = day <= 6 ? [540 + day * 18, 780 + day * 45, 1130 + day * 25] : [500 + day * 10, 930 + day * 10]
            for (i, minute) in times.enumerated() {
                let date = try XCTUnwrap(calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start))
                let duration = i == 0 ? 3000 : (day % 3 + 1) * 900
                sessions.append(["id": "window-\(i)-\(day)", "task": i == 0 ? "Write a chapter" : "Review notes",
                                 "startedAt": Int(date.timeIntervalSince1970 * 1000), "durationSeconds": duration,
                                 "targetSeconds": 2700, "interruptions": i, "mood": i == 0 ? 8 : 6])
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": [], "sessions": sessions] as [String: Any])
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = try XCTUnwrap(String(data: data, encoding: .utf8))
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        func capture(_ title: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = title
            shot.lifetime = .keepAlways
            add(shot)
        }
        app.launch()
        let invitation = app.buttons["rhythm.open"]
        XCTAssertTrue(invitation.waitForExistence(timeout: 10))
        capture("Your window on Today")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["history.weekPeak"].waitForExistence(timeout: 8))
        capture("Seven days in History")
        app.buttons["history.insights"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["insights.dates"].waitForExistence(timeout: 8))
        capture("Insights with previous week")
        for _ in 0..<3 where !invitation.isHittable { app.swipeUp() }
        invitation.tap()
        let later = app.buttons["Later window"]
        XCTAssertTrue(later.waitForExistence(timeout: 8))
        capture("Focus window dial")
        let time = app.staticTexts["rhythm.time"]
        let original = time.label
        later.tap()
        XCTAssertNotEqual(time.label, original)
        app.buttons["Earlier window"].tap()
        XCTAssertEqual(time.label, original)
        let median = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Median session")).firstMatch
        for _ in 0..<4 {
            if median.exists && median.frame.midY < app.frame.height * 0.55 { break }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.8))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.46))
            from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        XCTAssertTrue(median.exists)
        capture("Compare focus windows")
        let start = app.buttons["rhythm.try"]
        func reveal(_ button: XCUIElement, towardTop: Bool) {
            // The compact List recycles its earlier rows while the comparisons are visible.
            for _ in 0..<5 {
                if button.exists && button.isHittable { break }
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: towardTop ? 0.35 : 0.70))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: towardTop ? 0.70 : 0.35))
                from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        reveal(start, towardTop: true)
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let end = app.buttons["rhythm.end"]
        let progress = app.descendants(matching: .any).matching(identifier: "rhythm.progress").firstMatch
        reveal(end, towardTop: false)
        XCTAssertTrue(end.waitForExistence(timeout: 8))
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        capture("Seven day experiment")
        app.terminate()
        app.launch()
        XCTAssertTrue(invitation.waitForExistence(timeout: 10))
        XCTAssertTrue(invitation.label.contains("experiment"), invitation.label)
        capture("Experiment on Today")
        invitation.tap()
        XCTAssertTrue(later.waitForExistence(timeout: 6))
        reveal(end, towardTop: false)
        end.tap()
        let confirmation = app.buttons["Remove experiment"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 6))
        confirmation.tap()
        reveal(start, towardTop: true)
        XCTAssertTrue(start.waitForExistence(timeout: 6))
    }

    func testChooseTrackingWithoutChangingTimerOrRequestingPermission() throws {
        guard #available(iOS 17.4, *) else { throw XCTSkip("Tracking needs iOS 17.4") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["App blocking"].tap()
        let track = app.segmentedControls.buttons["Track time"]
        XCTAssertTrue(track.waitForExistence(timeout: 8))
        track.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in track.isSelected }, object: track)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 6), .completed)
        XCTAssertTrue(app.buttons["Allow Screen Time access"].exists || app.buttons["Choose apps"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Off-task settings"
        shot.lifetime = .keepAlways
        add(shot)
        app.navigationBars["App blocking"].buttons["Done"].tap()
        app.buttons["App blocking"].tap()
        XCTAssertTrue(track.waitForExistence(timeout: 8))
        XCTAssertTrue(track.isSelected)
        app.segmentedControls.buttons["Block apps"].tap()
        app.navigationBars["App blocking"].buttons["Done"].tap()
    }

    func testExploreHeatmapQualityAndMood() throws {
        continueAfterFailure = false
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var sessions: [[String: Any]] = []
        for index in 1...6 {
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -index, to: today))
            for hour in [9, 17] {
                let morning = hour == 9
                let actualHour = morning ? [9, 8, 10, 9, 8, 10][index - 1] : [17, 19, 18, 17, 20, 18][index - 1]
                let start = try XCTUnwrap(calendar.date(bySettingHour: actualHour, minute: (index % 3) * 20, second: 0, of: date))
                sessions.append(["id": "sample-\(index)-\(hour)", "task": morning ? "Writing — First draft" : "Research — Field notes",
                                 "startedAt": Int(start.timeIntervalSince1970 * 1000),
                                 "durationSeconds": morning ? 1800 + index * 120 : 3600 + index * 240, "interruptions": morning ? 0 : 2,
                                 "mood": morning ? 9 - index % 2 : 4 + index % 3])
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": [], "sessions": sessions] as [String: Any])
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = try XCTUnwrap(String(data: data, encoding: .utf8))
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let history = app.tabBars.buttons["History"]
        history.tap()
        if !app.navigationBars["History"].waitForExistence(timeout: 5) { history.tap() }
        let insights = app.buttons["history.insights"]
        XCTAssertTrue(insights.waitForExistence(timeout: 20), app.debugDescription)
        insights.tap()
        func open(_ id: String) {
            let link = app.buttons["insights." + id]
            _ = link.waitForExistence(timeout: 4)
            for _ in 0..<3 where !link.isHittable { app.swipeUp() }
            link.tap()
        }
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func capture(_ name: String) {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        open("heatmap")
        let grid = element("insights.heatmap.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        capture("Focus heatmap")
        grid.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.35)).tap()
        XCTAssertTrue(element("heatmap.total").label.contains("0 sec"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        open("quality")
        let clean = element("quality.desktop.clean")
        XCTAssertTrue(clean.waitForExistence(timeout: 8))
        XCTAssertTrue(clean.label.contains("6 of 12"), clean.label)
        capture("Focus quality")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        open("mood")
        XCTAssertTrue(app.navigationBars["Mood trend"].waitForExistence(timeout: 8))
        // Capture the chart before scrolling. Swiping down when the first
        // session is already visible dismisses the entire Insights sheet.
        capture("Mood trend")
        let words = app.segmentedControls.buttons["Words"].firstMatch
        let numbers = app.segmentedControls.buttons["Numbers (1–10)"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), app.debugDescription)
        words.tap()
        XCTAssertTrue(words.isSelected)
        capture("Mood input")
        numbers.tap()
        XCTAssertTrue(numbers.isSelected)
        let last = app.buttons["insights.session.sample-1-17"]
        for _ in 0..<3 where !last.isHittable { app.swipeUp() }
        XCTAssertTrue(last.label.contains("Mood 5/10"), last.label)
        last.tap()
        XCTAssertTrue(app.navigationBars["Session note"].waitForExistence(timeout: 8))
    }
}

extension FocusAnalyticsTests {
    func testNewTaskAndSessionReflection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Add a task"].tap()
        let title = app.textFields["What will you work on?"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        captureScreen("New task", in: app)
        title.typeText("Practice scales #Guitar 15m")
        let start = app.buttons["task.addAndBegin"]
        XCTAssertTrue(app.buttons["task.add"].isHittable && start.isHittable)
        captureScreen("Quick entry", in: app)
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 12))
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        let reflection = app.descendants(matching: .any).matching(identifier: "review.reflection").firstMatch
        XCTAssertTrue(reflection.waitForExistence(timeout: 12))
        reflection.tap()
        reflection.typeText("Slowing down helped.")
        let done = app.buttons["Done editing note"]
        if done.waitForExistence(timeout: 3) && done.isHittable { done.tap() }
        captureScreen("Reflection", in: app)
        let finish = app.buttons["Finish task"]
        if !finish.isHittable { app.swipeUp() }
        finish.tap()
        XCTAssertTrue(app.buttons["Add a task"].waitForExistence(timeout: 10))
        app.tabBars.buttons["History"].tap()
        let row = app.buttons.matching(identifier: "history.entry").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        if !row.isHittable { app.swipeUp() }
        row.tap()
        let saved = app.descendants(matching: .any).matching(identifier: "history.reflection").firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertEqual(saved.value as? String, "Slowing down helped.")
        captureScreen("Reflection in History", in: app)
    }

    func testPersonalAppearanceAndCharacterStats() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let plan: [[String: Any]] = [
            ["id": "essay", "title": "Study — Read a chapter", "day": formatter.string(from: Date()), "targetMinutes": 25]
        ]
        let entries: [[String: Any]] = (1...12).map { index in
            let date = Calendar.current.date(byAdding: .day, value: -index, to: Date())!
            return ["id": "read-\(index)", "task": "Study notes", "subject": index % 3 == 0 ? "Guitar" : "Study",
                    "startedAt": Int(date.timeIntervalSince1970 * 1000), "durationSeconds": index % 3 == 0 ? 900 : 2100]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 3, "dailyItems": plan, "sessions": entries] as [String: Any])
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchEnvironment["DEEP_UI_TEST_BACKUP"] = try XCTUnwrap(String(data: data, encoding: .utf8))
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let appearance = app.buttons["today.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 12))
        appearance.tap()
        let scene = app.buttons["appearance.scene.Corcoran"]
        XCTAssertTrue(scene.waitForExistence(timeout: 8))
        scene.tap()
        XCTAssertTrue(scene.isSelected)
        captureScreen("Appearance", in: app)
        let moss = app.buttons["appearance.color.Moss"]
        if !moss.isHittable { app.swipeUp() }
        XCTAssertTrue(moss.isHittable)
        moss.tap()
        XCTAssertTrue(moss.isSelected)
        captureScreen("Accent controls", in: app)
        app.buttons["appearance.done"].tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["today.growth"].waitForExistence(timeout: 8))
        captureScreen("Corcoran Today", in: app)
        appearance.tap()
        XCTAssertTrue(scene.waitForExistence(timeout: 8))
        XCTAssertTrue(scene.isSelected)
        if !moss.isHittable { app.swipeUp() }
        XCTAssertTrue(moss.isSelected)
        app.buttons["Cancel"].tap()
        let growth = app.buttons["today.growth"]
        XCTAssertTrue(growth.waitForExistence(timeout: 8))
        growth.tap()
        let stat = app.buttons["growth.trait.depth"]
        XCTAssertTrue(stat.waitForExistence(timeout: 8))
        if !stat.isHittable { app.swipeUp() }
        XCTAssertTrue((stat.value as? String)?.contains("Level 2") == true)
        stat.tap()
        XCTAssertTrue(app.staticTexts["growth.explanation"].waitForExistence(timeout: 6))
        captureScreen("Character stats", in: app)
        app.tabBars.buttons["Today"].tap()
        if !appearance.waitForExistence(timeout: 2) { app.navigationBars.buttons.element(boundBy: 0).tap() }
        app.buttons["Add a task"].tap()
        let start = app.buttons["task.addAndBegin"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        app.textFields["What will you work on?"].typeText("Read a chapter #Study 25m")
        captureScreen("Corcoran dial", in: app)
        start.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 8))
        captureScreen("Corcoran focus", in: app)
    }

    func testMuseumGalleryAndRotatingTimer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let device = XCUIDevice.shared
        device.orientation = .portrait
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let appearance = app.buttons["today.appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 12))
        appearance.tap()
        let gallery = app.buttons["appearance.gallery"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 8))
        gallery.tap()
        let painting = app.buttons["appearance.scene.MoonWatch"]
        XCTAssertTrue(painting.waitForExistence(timeout: 8))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        captureScreen("Museum collection", in: app)
        let historic = app.buttons["Historic Montana"]
        XCTAssertTrue(historic.waitForExistence(timeout: 6))
        historic.tap()
        XCTAssertTrue(app.buttons["appearance.scene.SunRiver"].waitForExistence(timeout: 10))
        captureScreen("Historic Montana", in: app)
        app.buttons["All"].tap()
        search.tap()
        search.typeText("Friedrich")
        XCTAssertFalse(app.buttons["appearance.scene.Corcoran"].exists)
        XCTAssertTrue(painting.isHittable)
        painting.tap()
        XCTAssertTrue(gallery.waitForExistence(timeout: 6))
        XCTAssertTrue(painting.isSelected)
        captureScreen("Moon Watch preview", in: app)
        app.buttons["appearance.done"].tap()
        XCTAssertTrue(appearance.waitForExistence(timeout: 8))
        app.buttons["Add a task"].tap()
        let name = app.textFields["What will you work on?"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.typeText("Read the field notes")
        app.buttons["task.addAndBegin"].tap()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8))
        captureScreen("Moon Watch focus", in: app)
        // UIDevice can finish its rotation before SwiftUI has replaced the controls.
        // Wait for the new layout and a reachable button, then test the timer value.
        func waitForLayout(landscape: Bool, button: XCUIElement) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let frame = app.frame
                return (landscape ? frame.width > frame.height : frame.height > frame.width)
                    && button.exists && button.isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        }
        device.orientation = .landscapeLeft
        waitForLayout(landscape: true, button: pause)
        // The app snapshot can be cropped to the previous portrait bounds.
        // Capture the whole display after UIKit completes rotation.
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "Landscape timer"
        landscape.lifetime = .keepAlways
        add(landscape)
        pause.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
        let timer = app.descendants(matching: .any)["session.countdown"]
        let time = timer.value as? String
        XCTAssertNotNil(time)
        device.orientation = .portrait
        waitForLayout(landscape: false, button: resume)
        XCTAssertEqual(timer.value as? String, time)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 6))
    }
}
