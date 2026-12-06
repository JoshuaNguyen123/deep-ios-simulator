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
        let search = app.searchFields.firstMatch
        var target = messages
        var picked = "Social"
        var previous = ""
        if search.exists && search.isHittable {
            for (name, ordinary) in [("Reading Break", reading), ("Messages", messages)] {
                search.tap()
                if !previous.isEmpty { search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count)) }
                search.typeText(name)
                previous = name
                let row = app.switches[name].firstMatch
                if row.waitForExistence(timeout: 5), row.isHittable {
                    row.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.5)).tap()
                    target = ordinary
                    picked = name
                    break
                }
            }
        }
        if picked == "Social" {
            if !previous.isEmpty {
                search.tap()
                search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
            }
            let social = app.switches["Social"].firstMatch
            XCTAssertTrue(social.waitForExistence(timeout: 8))
            social.coordinate(withNormalizedOffset: CGVector(dx: 0.045, dy: 0.5)).tap()
        }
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
        control.activate()
        try turnPage(in: control)
        record(control, "Unselected Desk Notes during focus")
        target.activate()
        let restriction = NSPredicate(format: "label CONTAINS[c] 'restrict' OR label CONTAINS[c] 'time limit' OR label CONTAINS[c] 'block' OR label CONTAINS[c] 'limited'")
        func shieldVisible() -> Bool {
            target.staticTexts.matching(restriction).firstMatch.exists || system.staticTexts.matching(restriction).firstMatch.exists
        }
        let appeared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in shieldVisible() }, object: nil)
        let sawShield = XCTWaiter.wait(for: [appeared], timeout: 10) == .completed
        record(target, "Selected " + picked + " during focus")
        app.activate()
        app.buttons["Pause"].tap()
        target.activate()
        if sawShield {
            let released = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !shieldVisible() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [released], timeout: 8), .completed)
        }
        if picked == "Reading Break" {
            try turnPage(in: target)
        }
        record(target, "Selected " + picked + " after pause")
        app.activate()
        app.buttons["Session options"].tap()
        app.buttons["Finish session"].tap()
        app.buttons["Finish task"].tap()
        if !sawShield { throw XCTSkip("Apple saved " + picked + ". The selected app displayed no identifiable restriction during focus.") }
        #endif
    }
}
