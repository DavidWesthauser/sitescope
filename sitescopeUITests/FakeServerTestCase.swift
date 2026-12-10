import XCTest

/// Starts the app on the server in memory (`FakeSupabase`): no account, no `Secrets.xcconfig` and no internet needed,
/// and every test starts with the same data: "Demo project" → "Main building" → "Kitchen".
class FakeServerTestCase: XCTestCase {
    let password = "sitescope-local-2026!"
    private(set) var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        launch(reset: true)
    }

    /// Without `reset`, the phone's files of the last launch are still there.
    func launch(reset: Bool = false, roomsOffline: Bool = false) {
        app = XCUIApplication()
        // English whatever the simulator speaks, so texts can be checked.
        app.launchArguments = [
            "-fakeServer", "-disableAnimations", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-app.language",
            "",
        ]
        if reset { app.launchArguments.append("-fakeServerReset") }
        if roomsOffline { app.launchArguments.append("-fakeServerRoomsOffline") }
        app.launch()
    }

    /// Signs in as one of the accounts: manager (responsible), member, viewer (view only), outsider (no access).
    func signIn(as name: String) {
        type("\(name)@sitescope.test", into: app.textFields["auth.email"])
        type(password, into: app.secureTextFields["auth.password"])
        app.buttons["auth.submit"].tap()
        waitForProjects()
    }
    func waitForProjects() {
        XCTAssertTrue(app.buttons["projects.new"].waitForExistence(timeout: 10), "Signed in")
        // iOS may offer to save the password, over the app.
        let notNow = app.buttons["Not Now"].firstMatch
        if notNow.waitForExistence(timeout: 2) { notNow.tap() }
    }

    func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
    }
    /// Taps a row of a list by its title.
    func open(_ title: String) {
        let row = row(title)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(title) is in the list")
        scroll(to: row)
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "\(title) is open")
    }
    func row(_ title: String) -> XCUIElement {
        app.buttons.containing(.staticText, identifier: title).firstMatch
    }
    /// Lists create rows only when they come into view.
    func scroll(to element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
    }
    func scrollToTheEnd() { for _ in 0..<5 { app.swipeUp() } }
    /// Fills in the dialog that asks for the name of something new.
    func create(_ button: String, named name: String) {
        let button = app.buttons[button]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        scroll(to: button)
        button.tap()
        let create = app.alerts.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled, "Nothing can be created without a name")
        app.alerts.textFields.firstMatch.typeText(name)
        create.tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10), "\(name) was created")
    }
}
