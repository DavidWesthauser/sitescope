import XCTest

/// Adding yourself as a viewer of your own new project goes through `grant_access` on the hosted database and must
/// not fail (it failed with "relation public.organization does not exist" after organizations were dropped).
final class SharingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Requires a configured backend and sitescope_TEST_EMAIL/PASSWORD in the test process environment.
    func testAddYourselfAsViewer() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["sitescope_TEST_EMAIL"], let password = env["sitescope_TEST_PASSWORD"] else {
            throw XCTSkip(
                "Configure a dedicated backend test account using sitescope_TEST_EMAIL and sitescope_TEST_PASSWORD.")
        }
        let app = XCUIApplication()
        app.launchArguments.append("-disableAnimations")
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
        let title = "UITest-Share-" + String(UUID().uuidString.prefix(8))
        let new = app.buttons["projects.new"]
        XCTAssertTrue(new.waitForExistence(timeout: 20))
        new.tap()
        app.alerts.textFields.firstMatch.typeText(title)
        app.alerts.buttons["Create"].tap()
        let row = app.buttons.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()

        let share = app.buttons["project.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        let field = app.textFields["access.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(email)  // The role starts at the viewer role (external).
        app.buttons["access.grant"].tap()

        // Success closes the sheet; a failure keeps it open with the error in its footer.
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: field)
        if XCTWaiter.wait(for: [closed], timeout: 20) != .completed {
            let texts = app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | ")
            app.buttons["Cancel"].firstMatch.tap()
            deleteProject(in: app)
            XCTFail("Adding yourself as a viewer failed. Sheet texts: \(texts)")
            return
        }
        XCTAssertFalse(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'does not exist'")).firstMatch.exists)
        deleteProject(in: app)
    }

    private func deleteProject(in app: XCUIApplication) {
        let delete = app.buttons["project.delete"]
        for _ in 0..<8 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        let confirm = app.buttons["project.delete.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["projects.new"].waitForExistence(timeout: 20))
    }
}
