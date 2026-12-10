import XCTest

/// The flows the app stands on, as a person does them: tapping and typing through the real screens.
final class UserFlowTests: FakeServerTestCase {
    /// Error case: a wrong password says so and lets nobody in; the right one afterwards works.
    func testSigningInWithAWrongPasswordAndThenTheRightOne() {
        type("manager@sitescope.test", into: app.textFields["auth.email"])
        type("wrong", into: app.secureTextFields["auth.password"])
        app.buttons["auth.submit"].tap()

        XCTAssertTrue(app.staticTexts["The email or password is wrong."].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["projects.new"].exists, "Still signed out")

        let field = app.secureTextFields["auth.password"]
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + password)
        app.buttons["auth.submit"].tap()
        waitForProjects()
        XCTAssertTrue(row("Demo project").waitForExistence(timeout: 10))
    }

    /// The whole structure: project, house and room are created, the room is renamed and deleted.
    func testCreatingRenamingAndDeletingARoom() {
        signIn(as: "manager")
        create("projects.new", named: "New project")
        open("New project")
        create("houses.new", named: "New house")
        open("New house")
        create("rooms.new", named: "Bathroom")
        open("Bathroom")

        app.buttons["record.edit"].tap()
        let name = app.textFields["room.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Bathroom".count) + "Shower")
        app.buttons["record.edit"].tap()
        XCTAssertTrue(app.navigationBars["Shower"].waitForExistence(timeout: 10))

        // Deleting takes Edit first.
        let delete = app.buttons["room.delete"]
        scrollToTheEnd()
        XCTAssertFalse(delete.exists, "Deleting is hidden until Edit is tapped")
        app.buttons["record.edit"].tap()
        scroll(to: delete)
        delete.tap()
        app.buttons["room.delete.confirm"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New house"].waitForExistence(timeout: 10))
        XCTAssertFalse(row("Shower").exists)
    }

    /// Error case: the connection is gone. The room waits on the phone, survives quitting the app and uploads later.
    func testARoomCreatedOfflineSurvivesARelaunchAndUploads() {
        launch(reset: true, roomsOffline: true)
        signIn(as: "manager")
        open("Demo project")
        open("Main building")
        create("rooms.new", named: "Cellar")
        XCTAssertTrue(app.staticTexts["1 change waiting to upload"].waitForExistence(timeout: 10))

        app.terminate()
        launch()
        signIn(as: "manager")
        open("Demo project")
        open("Main building")
        XCTAssertTrue(row("Cellar").waitForExistence(timeout: 10), "Nothing was lost")
        XCTAssertFalse(app.staticTexts["1 change waiting to upload"].exists)
        // The rename button is only there once the server knows the room.
        open("Cellar")
        XCTAssertTrue(app.buttons["record.edit"].waitForExistence(timeout: 10))
    }

    /// Roles: someone with "View Only" can look at everything and change nothing.
    func testViewOnlySeesTheRoomsButNoWayToChangeThem() {
        signIn(as: "viewer")
        open("Demo project")
        open("Main building")
        XCTAssertTrue(row("Kitchen").waitForExistence(timeout: 10))
        scrollToTheEnd()
        XCTAssertTrue(app.staticTexts["Responsible"].exists, "The end of the screen is reached")
        for button in ["rooms.new", "house.share", "record.edit", "house.delete"] {
            XCTAssertFalse(app.buttons[button].exists, button)
        }
    }

    /// Sharing with an unknown email fails visibly; with the right one the other person gets in.
    func testSharingAProjectLetsTheOtherPersonIn() {
        signIn(as: "manager")
        open("Demo project")
        let share = app.buttons["project.share"]
        scroll(to: share)
        share.tap()
        let email = app.textFields["access.email"]
        type("nobody@sitescope.test", into: email)
        app.buttons["access.grant"].tap()
        XCTAssertTrue(app.staticTexts["No active account with this email."].waitForExistence(timeout: 10))

        email.tap()
        email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30) + "outsider@sitescope.test")
        app.buttons["access.grant"].tap()
        XCTAssertTrue(email.waitForNonExistence(timeout: 10), "The sheet closes")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["settings.open"].tap()
        let signOut = app.buttons["settings.signOut"]
        scroll(to: signOut)
        signOut.tap()
        app.alerts.buttons["Sign Out"].tap()
        signIn(as: "outsider")
        XCTAssertTrue(row("Demo project").waitForExistence(timeout: 10))
    }

    /// Comments: what is posted on a house shows there.
    func testCommentingOnAHouse() {
        signIn(as: "viewer")
        open("Demo project")
        open("Main building")
        let comments = app.buttons["comments.open"]
        scroll(to: comments)
        comments.tap()
        let post = app.buttons["comments.post"]
        XCTAssertTrue(post.waitForExistence(timeout: 10))
        XCTAssertFalse(post.isEnabled, "An empty comment cannot be posted")
        let field = app.descendants(matching: .any)["comments.field"].firstMatch
        field.tap()
        field.typeText("The fuse box is locked")
        post.tap()
        XCTAssertTrue(app.staticTexts["The fuse box is locked"].waitForExistence(timeout: 10))
    }
}
