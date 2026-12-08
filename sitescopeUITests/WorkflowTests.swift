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
        // iOS may offer to save the password after signing in; it would cover the next alert.
        let notNow = app.buttons["Not Now"].firstMatch
        if notNow.waitForExistence(timeout: 3) { notNow.tap() }
        let title = "UITest-" + String(UUID().uuidString.prefix(8))
        create(in: app, button: "projects.new", name: title)
        open(title, in: app)
        create(in: app, button: "houses.new", name: "Test house")
        open("Test house", in: app)
        create(in: app, button: "rooms.new", name: "Test room")
        open("Test room", in: app)
        renameInEditMode(in: app, field: "room.name", current: "Test room", to: "Renamed room")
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
    /// Opens a list row by its title: the row is a button containing the title, scrolled into view first.
    private func open(_ title: String, in app: XCUIApplication) {
        let row = app.buttons.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
    }
    /// Deletes through the button in the screen's last section; nothing happens before the confirmation.
    private func delete(in app: XCUIApplication, button: String) {
        // Lists create rows lazily: the last section only exists once it is scrolled into view.
        let delete = app.buttons[button]
        for _ in 0..<8 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        let confirm = app.buttons["\(button).confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }
    /// Renames Contacts-style: Edit in the navigation bar, replace the name in the field at the top, then Done.
    private func renameInEditMode(in app: XCUIApplication, field identifier: String, current: String, to value: String)
    {
        let edit = app.buttons["record.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let field = app.textFields[identifier]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + value)
        edit.tap()  // Done.
    }
}
