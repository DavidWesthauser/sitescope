import XCTest

final class WorkflowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }
    private func makeApp() -> XCUIApplication {
        let app = XCUIApplication()
        if !app.launchArguments.contains("-disableAnimations") { app.launchArguments.append("-disableAnimations") }
        return app
    }

    /// Signed out, the app shows only the sign-in screen. Signing in needs an email and a password; a new account
    /// needs at least 6 characters (existing accounts are never locked out by the rule).
    func testAppRequiresSignIn() throws {
        let app = makeApp()
        app.launch()
        guard app.buttons["auth.submit"].waitForExistence(timeout: 5) else {
            throw XCTSkip("A saved login on this simulator opened the projects; sign out first.")
        }
        XCTAssertFalse(app.buttons["projects.new"].exists, "Nothing but sign-in is reachable while signed out")
        XCTAssertFalse(app.buttons["auth.submit"].isEnabled)
        app.textFields["auth.email"].tap()
        app.textFields["auth.email"].typeText("someone@example.test")
        app.secureTextFields["auth.password"].tap()
        app.secureTextFields["auth.password"].typeText("short")  // 5 characters.
        XCTAssertTrue(app.buttons["auth.submit"].isEnabled, "Signing in takes any password")
        app.buttons["Create Account"].tap()
        XCTAssertFalse(app.buttons["auth.submit"].isEnabled, "New passwords under 6 characters are rejected")
    }

    /// Requires a configured backend and sitescope_TEST_EMAIL/PASSWORD in the test process environment.
    func testCreateProjectHouseRoomRenameAndDelete() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["sitescope_TEST_EMAIL"], let password = env["sitescope_TEST_PASSWORD"] else {
            throw XCTSkip(
                "Configure a dedicated backend test account using sitescope_TEST_EMAIL and sitescope_TEST_PASSWORD.")
        }
        let app = makeApp()
        app.launch()
        if app.textFields["auth.email"].waitForExistence(timeout: 5) {
            app.textFields["auth.email"].tap()
            app.textFields["auth.email"].typeText(email)
            app.secureTextFields["auth.password"].tap()
            app.secureTextFields["auth.password"].typeText(password)
            app.buttons["auth.submit"].tap()
        }
        let title = "UITest-" + String(UUID().uuidString.prefix(8))
        create(in: app, button: "projects.new", name: title)
        app.staticTexts[title].tap()
        create(in: app, button: "houses.new", name: "Test house")
        app.staticTexts["Test house"].tap()
        create(in: app, button: "rooms.new", name: "Test room")
        app.staticTexts["Test room"].tap()
        renameFromTitle(in: app, current: "Test room", to: "Renamed room")
        XCTAssertTrue(app.navigationBars["Renamed room"].waitForExistence(timeout: 10))
        delete(in: app, button: "room.delete")
        app.navigationBars.buttons.element(boundBy: 0).tap()  // House → project.
        delete(in: app, button: "project.delete")
        XCTAssertTrue(app.buttons["projects.new"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts[title].exists)
    }

    private func create(in app: XCUIApplication, button: String, name: String) {
        XCTAssertTrue(app.buttons[button].waitForExistence(timeout: 20))
        app.buttons[button].tap()
        XCTAssertFalse(app.alerts.buttons["Create"].isEnabled)  // Empty input is rejected visibly.
        app.alerts.textFields.firstMatch.typeText(name)
        let action = app.alerts.buttons["Create"]
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true AND isHittable == true"), object: action)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        action.tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 20))
    }
    /// Deletes through the button in the screen's last section; nothing happens before the confirmation.
    private func delete(in app: XCUIApplication, button: String) {
        let delete = app.buttons[button]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirm = app.buttons["\(button).confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }
    /// Renames through the title menu (navigation title bound to the name): tap the title, choose Rename, replace
    /// the text and commit with Return.
    private func renameFromTitle(in app: XCUIApplication, current: String, to value: String) {
        let title = app.navigationBars[current].buttons[current].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        let field = app.navigationBars.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + value + "\n")
    }
}
