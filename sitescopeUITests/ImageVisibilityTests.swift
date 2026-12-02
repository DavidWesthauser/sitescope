import XCTest

/// A project that already has an image shows it right away, not only in edit mode. Needs a configured backend,
/// sitescope_TEST_EMAIL/PASSWORD and sitescope_IMAGE_PROJECT: the name of a project of that account with an image.
final class ImageVisibilityTests: XCTestCase {
    func testImageShowsOutsideEditMode() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["sitescope_TEST_EMAIL"], let password = env["sitescope_TEST_PASSWORD"],
            let project = env["sitescope_IMAGE_PROJECT"]
        else { throw XCTSkip("Set sitescope_TEST_EMAIL, sitescope_TEST_PASSWORD and sitescope_IMAGE_PROJECT.") }
        let app = XCUIApplication()
        app.launch()
        if app.textFields["auth.email"].waitForExistence(timeout: 5) {
            app.textFields["auth.email"].tap()
            app.textFields["auth.email"].typeText(email)
            app.secureTextFields["auth.password"].tap()
            app.secureTextFields["auth.password"].typeText(password)
            app.buttons["auth.submit"].tap()
        }
        let row = app.buttons.containing(.staticText, identifier: project).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        XCTAssertTrue(app.navigationBars[project].waitForExistence(timeout: 10))
        let image = app.descendants(matching: .any)["Image of \(project)"]
        let shown = image.waitForExistence(timeout: 10)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "project-with-image"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(shown, "The image shows without tapping Edit")
    }
}
