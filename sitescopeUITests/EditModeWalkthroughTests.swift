import XCTest

/// Walks through a project screen the way a person would and keeps a screenshot of each step, so the layout can be
/// checked without a simulator window: plain title, Edit mode with the name field and the image's Edit menu, one
/// Done above the keyboard for the description, Add People and the Comments row. Needs a configured backend and
/// sitescope_TEST_EMAIL/PASSWORD; it creates one test project and deletes it again.
final class EditModeWalkthroughTests: XCTestCase {
    func testProjectScreenInAndOutOfEditMode() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["sitescope_TEST_EMAIL"], let password = env["sitescope_TEST_PASSWORD"] else {
            throw XCTSkip("Set sitescope_TEST_EMAIL and sitescope_TEST_PASSWORD to run against the backend.")
        }
        let app = XCUIApplication()
        app.launch()
        if app.textFields["auth.email"].waitForExistence(timeout: 5) {
            app.textFields["auth.email"].tap()
            app.textFields["auth.email"].typeText(email)
            app.secureTextFields["auth.password"].tap()
            app.secureTextFields["auth.password"].typeText(password)
            app.buttons["auth.submit"].tap()
        }
        XCTAssertTrue(app.buttons["projects.new"].waitForExistence(timeout: 20))
        let title = "UITest-" + String(UUID().uuidString.prefix(8))
        app.buttons["projects.new"].tap()
        app.alerts.textFields.firstMatch.typeText(title)
        app.alerts.buttons["Create"].tap()
        let row = app.buttons.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()

        // Outside edit mode: plain title, Edit and Add People in the bar, no name field.
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["record.edit"].exists)
        XCTAssertTrue(app.buttons["Add People"].exists)
        XCTAssertFalse(app.textFields["project.name"].exists)
        XCTAssertTrue(app.buttons["comments.open"].exists)
        keep(app, "1-project")

        // Edit mode: the name field at the top and the image's Edit menu.
        app.buttons["record.edit"].tap()
        XCTAssertTrue(app.textFields["project.name"].waitForExistence(timeout: 5))
        keep(app, "2-edit-mode")
        app.buttons["image.edit"].tap()
        XCTAssertTrue(app.buttons["Choose Photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Remove"].exists, "Nothing to remove without an image")
        keep(app, "3-image-menu")
        app.buttons["Choose Photo"].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: -40, dy: -40))
            .tap()  // Closes the menu without choosing.
        app.textFields["project.name"].tap()
        keep(app, "4-name-keyboard")
        app.buttons["record.edit"].tap()  // Done.
        XCTAssertFalse(app.textFields["project.name"].waitForExistence(timeout: 2))

        // The description is edited in place, with exactly one Done above the keyboard.
        let description =
            app.textViews["project.description"].exists
            ? app.textViews["project.description"] : app.textFields["project.description"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        description.tap()
        description.typeText("Walkthrough")
        let done = app.buttons.matching(NSPredicate(format: "label == 'Done'"))
        XCTAssertEqual(done.count, 1, "One Done button above the keyboard")
        keep(app, "5-description-keyboard")
        done.firstMatch.tap()

        // Clean up.
        let delete = app.buttons["project.delete"]
        for _ in 0..<8 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        delete.tap()
        app.buttons["project.delete.confirm"].firstMatch.tap()
        XCTAssertTrue(app.buttons["projects.new"].waitForExistence(timeout: 20))
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
