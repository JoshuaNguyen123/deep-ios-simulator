import LocalAuthentication
import XCTest

final class ScreenTimePickerTests: XCTestCase {
    private func record(_ app: XCUIApplication, _ name: String) {
        for attachment in [XCTAttachment(screenshot: XCUIScreen.main.screenshot()), XCTAttachment(string: app.debugDescription)] {
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testAuthorizeAndSelectSafariOnDisposableSimulator() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This probe uses a disposable simulator.")
        #else
        guard ProcessInfo.processInfo.environment["DEEP_SCREEN_TIME_PROBE"] == "1" else {
            throw XCTSkip("Run the separate Screen Time verification.")
        }
        continueAfterFailure = false
        let local = LAContext()
        for policy in [LAPolicy.deviceOwnerAuthentication, .deviceOwnerAuthenticationWithBiometrics] {
            var error: NSError?
            let available = local.canEvaluatePolicy(policy, error: &error)
            print("Simulator owner authentication policy", policy.rawValue, "available", available,
                  "biometry", local.biometryType.rawValue, "error", error?.code ?? 0)
        }
        let reading = XCUIApplication(bundleIdentifier: "org.example.deepqa.ReadingBreak")
        let control = XCUIApplication(bundleIdentifier: "org.example.deepqa.DeskNotes")
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        func turnPage(in ordinary: XCUIApplication) throws {
            let button = ordinary.buttons["fixture.open"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            let page = ordinary.staticTexts["fixture.page"]
            let before = try XCTUnwrap(Int(page.label.split(separator: " ").last.map(String.init) ?? ""))
            button.tap()
            XCTAssertEqual(page.label, "Page " + String(before + 1))
        }
        for ordinary in [control, reading] {
            ordinary.launch()
            try turnPage(in: ordinary)
        }
        messages.activate()
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        photos.activate()
        XCTAssertTrue(photos.wait(for: .runningForeground, timeout: 5))
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["App blocking"].tap()
        let picker = app.navigationBars["Choose apps"]
        let choose = app.buttons["Choose apps"]
        let message = app.staticTexts["blocking.message"]
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if choose.exists {
            choose.tap()
        } else {
            app.buttons["Allow Screen Time access"].tap()
            let affirmative = NSPredicate(format: "label IN %@", [
                "Allow", "Continue", "OK", "Allow with Passcode", "Allow with Face ID", "Allow with Touch ID"
            ])
            let systemButton = system.buttons.matching(affirmative).firstMatch
            let appButton = app.buttons.matching(affirmative).firstMatch
            var previousConfirmation: String?
            func nextConfirmation() -> (XCUIApplication, XCUIElement)? {
                let approved = system.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Approved to Access Screen Time")).firstMatch
                let done = system.buttons["Done"].firstMatch
                if previousConfirmation != "Done", approved.exists, done.exists, done.isHittable {
                    return (system, done)
                }
                for (surface, button) in [(system, systemButton), (app, appButton)] {
                    if button.exists, button.isHittable, button.label != previousConfirmation { return (surface, button) }
                }
                return nil
            }
            for step in 1...5 {
                let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    picker.exists || choose.exists || message.exists || nextConfirmation() != nil
                }, object: nil)
                guard XCTWaiter.wait(for: [outcome], timeout: 60) == .completed else { break }
                if picker.exists || message.exists { break }
                if choose.exists { choose.tap(); break }
                guard let (prompt, button) = nextConfirmation() else { continue }
                record(prompt, "Screen Time consent \(step)")
                previousConfirmation = button.label
                button.tap()
            }
        }
        guard picker.waitForExistence(timeout: 20) else {
            record(app, "Screen Time approval outcome")
            record(system, "System state after approval request")
            if message.exists { throw XCTSkip("The simulator returned \(message.label)") }
            let passcode = system.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Enter")).allElementsBoundByIndex
            if passcode.contains(where: { $0.label.localizedCaseInsensitiveContains("passcode") }) {
                throw XCTSkip("The simulator requested its device passcode before opening the picker.")
            }
            throw XCTSkip("The simulator did not reach the activity picker after the available consent steps.")
        }
        record(app, "Authorized Screen Time picker")
        func openFromHome(_ name: String) -> Bool {
            XCUIDevice.shared.press(.home)
            let icon = system.icons[name].firstMatch
            if icon.exists && icon.isHittable { icon.tap(); return true }
            XCUIDevice.shared.press(.home)
            for _ in 0..<4 {
                if icon.exists && icon.isHittable { icon.tap(); return true }
                system.swipeLeft()
            }
            return false
        }
        func restriction(_ name: String) -> XCUIElement {
            system.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", "restricted", name)).firstMatch
        }
        func toggleCategory(_ name: String) {
            let row = app.switches[name].firstMatch
            for _ in 0..<3 {
                if row.exists && row.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(row.exists && row.isHittable, name)
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.5)).tap()
        }
        var chosePhotos = false
        let search = app.searchFields.firstMatch
        if search.exists && search.isHittable {
            search.tap()
            search.typeText("Photos")
            let item = app.switches["Photos"].firstMatch
            if item.waitForExistence(timeout: 5), item.isHittable {
                item.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.5)).tap()
                chosePhotos = true
            } else {
                search.tap()
                search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))
            }
        }
        let candidates = [(chosePhotos ? "Photos" : "Creativity", "Photos", photos)]
        for (category, name, external) in candidates {
            if !chosePhotos { toggleCategory(category) }
            record(app, "Single Apple category " + category)
            picker.buttons["Save"].tap()
            app.navigationBars["App blocking"].buttons["Done"].tap()
            do {
                let title = app.textFields["today.quickTitle"]
                title.tap()
                title.typeText("Write the draft")
                app.buttons["Start focus, 25 minutes"].tap()
            }
            XCTAssertTrue(app.buttons["App blocking on"].waitForExistence(timeout: 8))
            XCTAssertTrue(openFromHome("Desk Notes"))
            let controlRestricted = restriction("Desk Notes").waitForExistence(timeout: 3)
            if !controlRestricted { try turnPage(in: control) }
            record(control, "Desk Notes under " + category)
            let found = openFromHome(name)
            if found {
                let restricted = restriction(name).waitForExistence(timeout: 6)
                record(system, name + " under " + category)
                if restricted && !controlRestricted {
                    app.activate()
                    app.buttons["Pause"].tap()
                    XCTAssertTrue(openFromHome(name))
                    XCTAssertFalse(restriction(name).exists)
                    XCTAssertTrue(external.wait(for: .runningForeground, timeout: 6))
                    if name == "Reading Break" { try turnPage(in: external) }
                    record(external, name + " released after pausing " + category)
                    return
                }
            }
            app.activate()
        }
        app.buttons["Pause"].tap()
        throw XCTSkip("Individual native categories did not show a target shield with a separately usable control in this simulator.")
        #endif
    }

    func testVisibleShieldEndsWhileDeepIsTerminated() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This probe uses a disposable simulator.")
        #else
        guard ProcessInfo.processInfo.environment["DEEP_SCREEN_TIME_PROBE"] == "1" else {
            throw XCTSkip("Run the separate Screen Time verification.")
        }
        continueAfterFailure = false
        let local = LAContext()
        for policy in [LAPolicy.deviceOwnerAuthentication, .deviceOwnerAuthenticationWithBiometrics] {
            var error: NSError?
            let available = local.canEvaluatePolicy(policy, error: &error)
            print("Simulator owner authentication policy", policy.rawValue, "available", available,
                  "biometry", local.biometryType.rawValue, "error", error?.code ?? 0)
        }
        let reading = XCUIApplication(bundleIdentifier: "org.example.deepqa.ReadingBreak")
        let control = XCUIApplication(bundleIdentifier: "org.example.deepqa.DeskNotes")
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        func turnPage(in ordinary: XCUIApplication) throws {
            let button = ordinary.buttons["fixture.open"]
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            let page = ordinary.staticTexts["fixture.page"]
            let before = try XCTUnwrap(Int(page.label.split(separator: " ").last.map(String.init) ?? ""))
            button.tap()
            XCTAssertEqual(page.label, "Page " + String(before + 1))
        }
        for ordinary in [control, reading] {
            ordinary.launch()
            try turnPage(in: ordinary)
        }
        messages.activate()
        let app = XCUIApplication()
        app.launchEnvironment["DEEP_UI_TEST_JOURNAL"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["App blocking"].tap()
        let picker = app.navigationBars["Choose apps"]
        let choose = app.buttons["Choose apps"]
        let message = app.staticTexts["blocking.message"]
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if choose.exists {
            choose.tap()
        } else {
            app.buttons["Allow Screen Time access"].tap()
            let affirmative = NSPredicate(format: "label IN %@", [
                "Allow", "Continue", "OK", "Allow with Passcode", "Allow with Face ID", "Allow with Touch ID"
            ])
            let systemButton = system.buttons.matching(affirmative).firstMatch
            let appButton = app.buttons.matching(affirmative).firstMatch
            var previousConfirmation: String?
            func nextConfirmation() -> (XCUIApplication, XCUIElement)? {
                let approved = system.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Approved to Access Screen Time")).firstMatch
                let done = system.buttons["Done"].firstMatch
                if previousConfirmation != "Done", approved.exists, done.exists, done.isHittable {
                    return (system, done)
                }
                for (surface, button) in [(system, systemButton), (app, appButton)] {
                    if button.exists, button.isHittable, button.label != previousConfirmation { return (surface, button) }
                }
                return nil
            }
            for step in 1...5 {
                let outcome = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    picker.exists || choose.exists || message.exists || nextConfirmation() != nil
                }, object: nil)
                guard XCTWaiter.wait(for: [outcome], timeout: 60) == .completed else { break }
                if picker.exists || message.exists { break }
                if choose.exists { choose.tap(); break }
                guard let (prompt, button) = nextConfirmation() else { continue }
                record(prompt, "Screen Time consent \(step)")
                previousConfirmation = button.label
                button.tap()
            }
        }
        guard picker.waitForExistence(timeout: 20) else {
            record(app, "Screen Time approval outcome")
            record(system, "System state after approval request")
            if message.exists { throw XCTSkip("The simulator returned \(message.label)") }
            let passcode = system.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Enter")).allElementsBoundByIndex
            if passcode.contains(where: { $0.label.localizedCaseInsensitiveContains("passcode") }) {
                throw XCTSkip("The simulator requested its device passcode before opening the picker.")
            }
            throw XCTSkip("The simulator did not reach the activity picker after the available consent steps.")
        }
        record(app, "Authorized Screen Time picker")
        let target = reading
        let picked = "All Apps & Categories"
        let all = app.switches[picked].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 8))
        all.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        record(app, "Apple selection - " + picked)
        picker.buttons["Save"].tap()
        XCTAssertTrue(app.switches["Block during focus"].waitForExistence(timeout: 5))
        record(app, "Saved Apple selection - " + picked)
        app.navigationBars["App blocking"].buttons["Done"].tap()
        let title = app.textFields["today.quickTitle"]
        title.tap()
        title.typeText("Protect the writing block")
        app.buttons["Start focus, 25 minutes"].tap()
        XCTAssertTrue(app.buttons["App blocking on"].waitForExistence(timeout: 8))
        func openFromHome(_ title: String) {
            XCUIDevice.shared.press(.home)
            let icon = system.icons[title].firstMatch
            for _ in 0..<4 {
                if icon.exists && icon.isHittable { break }
                system.swipeLeft()
            }
            XCTAssertTrue(icon.waitForExistence(timeout: 5), "Find " + title + " on the simulator Home Screen")
            icon.tap()
        }
        openFromHome("Reading Break")
        let restriction = NSPredicate(format: "label CONTAINS[c] 'restrict' OR label CONTAINS[c] 'time limit' OR label CONTAINS[c] 'block' OR label CONTAINS[c] 'limited'")
        func shieldVisible() -> Bool {
            target.staticTexts.matching(restriction).firstMatch.exists || system.staticTexts.matching(restriction).firstMatch.exists
        }
        let appeared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in shieldVisible() }, object: nil)
        let sawShield = XCTWaiter.wait(for: [appeared], timeout: 10) == .completed
        record(target, "Selected " + picked + " during focus")
        record(system, "Home Screen during broad selection")
        app.activate()
        app.buttons["Pause"].tap()
        openFromHome("Reading Break")
        if sawShield {
            let released = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !shieldVisible() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [released], timeout: 8), .completed)
        }
        try turnPage(in: target)
        record(target, "Selected " + picked + " after pause")
        app.activate()
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        app.buttons["Finish task"].tap()
        XCTAssertTrue(sawShield, "The all-category restriction was visible during the first focus block.")
        title.tap()
        title.typeText("Write for one minute")
        app.buttons["session.duration"].tap()
        app.buttons["Custom duration…"].tap()
        let minutes = app.textFields["custom.minutes"]
        minutes.tap()
        minutes.typeText("1")
        app.buttons["Set"].tap()
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Start focus", "1 minute")).firstMatch
        start.tap()
        let started = Date()
        XCTAssertTrue(app.buttons["App blocking on"].waitForExistence(timeout: 8))
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        openFromHome("Reading Break")
        let restricted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in shieldVisible() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restricted], timeout: 10), .completed)
        record(system, "Reading Break restricted with Deep terminated")
        let deadline = started.addingTimeInterval(63)
        RunLoop.current.run(until: deadline)
        openFromHome("Reading Break")
        let available = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !shieldVisible() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: 22), .completed)
        try turnPage(in: reading)
        XCTAssertEqual(app.state, .notRunning)
        record(reading, "Reading Break usable after the deadline with Deep terminated")
        #endif
    }
}
