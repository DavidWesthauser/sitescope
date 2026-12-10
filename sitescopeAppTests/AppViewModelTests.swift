import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

@MainActor final class AppViewModelTests: XCTestCase {
    static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("data.json")
    }
    func testOperationFailureReleasesBusyAndPreservesData() async throws {
        let appModel = AppViewModel(offlineFileURL: Self.temporaryFile())
        // Rooms can be created offline, so this works without a server.
        try await appModel.createRoom(in: House(project_id: UUID(), name: "House"), name: "Keep me")
        appModel.run { throw AppError.message("Network offline fixture") }
        XCTAssertTrue(appModel.busy)
        for _ in 0..<100 where appModel.busy { await Task.yield() }
        XCTAssertFalse(appModel.busy)
        XCTAssertEqual(appModel.rooms.map(\.name), ["Keep me"])
        XCTAssertEqual(appModel.error, "Network offline fixture")
    }
    func testActionStartedWhileBusyWaitsAndRuns() async {
        let appModel = AppViewModel()
        var order: [String] = []
        appModel.run {
            for _ in 0..<5 { await Task.yield() }  // Still running when the next action arrives.
            order.append("rename")
        }
        appModel.run { order.append("delete") }
        XCTAssertTrue(appModel.busy)
        for _ in 0..<200 where appModel.busy { await Task.yield() }
        XCTAssertFalse(appModel.busy)
        XCTAssertEqual(order, ["rename", "delete"], "The second action is queued, not dropped")
    }
    func testQueuedActionRunsAfterAFailure() async {
        let appModel = AppViewModel()
        var saved = false
        appModel.run { throw AppError.message("Save failed fixture") }
        appModel.run { saved = true }
        for _ in 0..<200 where appModel.busy { await Task.yield() }
        XCTAssertTrue(saved)
        XCTAssertEqual(appModel.error, "Save failed fixture")
    }
}

/// What people do, from the view model down to the HTTP request, against Supabase in memory (`FakeSupabase`).
@MainActor final class AppViewModelServerTests: XCTestCase {
    private typealias Server = FakeSupabase.State
    private var server: Server { FakeSupabase.state }
    private var folder: URL!
    private var appModel: AppViewModel!

    override func setUp() async throws {
        server.reset()
        folder = AppViewModelTests.temporaryFile().deletingLastPathComponent()
        appModel = AppViewModel(dataRoot: folder, server: FakeSupabase.server())
        try await signIn("manager")
    }
    private func signIn(_ name: String) async throws {
        _ = try await appModel.signIn(
            email: "\(name)@sitescope.test", password: FakeSupabase.password, register: false)
        await appModel.refresh()
    }
    private func assertFails(
        with text: String, file: StaticString = #filePath, line: UInt = #line, _ action: () async throws -> Void
    ) async {
        do {
            try await action()
            XCTFail("Expected “\(text)”", file: file, line: line)
        } catch {
            XCTAssertTrue(
                error.localizedDescription.contains(text), error.localizedDescription, file: file, line: line)
        }
    }

    /// Projects and houses cannot be changed offline. They must stay on the phone instead of vanishing there while
    /// they still exist on the server.
    func testDeletingAProjectOfflineIsRefusedAndKeepsIt() async throws {
        let project = try XCTUnwrap(appModel.projects.first)
        server.offline = true
        await appModel.refresh()
        await assertFails(with: "offline") { try await appModel.deleteProject(project) }
        XCTAssertEqual(appModel.projects.map(\.name), ["Demo project"])
        XCTAssertEqual(server.rows("projects").count, 1)
    }

    /// Deleting a project takes its houses and rooms off the phone as well.
    func testDeletedProjectTakesItsHousesAndRoomsAlong() async throws {
        XCTAssertEqual(appModel.rooms.map(\.name), ["Kitchen"])
        try await appModel.deleteProject(XCTUnwrap(appModel.projects.first))
        await appModel.refresh()
        XCTAssertTrue(appModel.projects.isEmpty && appModel.houses.isEmpty && appModel.rooms.isEmpty)
    }

    /// Two people rename the same room: the second must not silently overwrite the first.
    func testRenamingARoomSomeoneJustRenamedIsRefused() async throws {
        let room = try XCTUnwrap(appModel.rooms.first)
        server.change("rooms", id: Server.kitchen, ["name": "Kitchen 2", "changes_count": 1])
        await assertFails(with: "changed on another device") {
            try await appModel.renameRoom(room, name: "Bathroom")
        }
        XCTAssertEqual(server.rows("rooms").first?["name"] as? String, "Kitchen 2")
        XCTAssertEqual(appModel.rooms.first?.name, "Kitchen 2", "The other person's name shows at once")
    }

    /// The app cannot see emails, so changing a role asks for it. With the email of someone else, that person must
    /// not end up with access.
    func testChangingARoleWithTheWrongEmailGivesNobodyAccess() async throws {
        let project = AccessScope.project(try XCTUnwrap(appModel.projects.first))
        let grants = try await appModel.grants(on: project)
        let grant = try XCTUnwrap(grants.first)
        await assertFails(with: "belongs to another account") {
            try await appModel.changeRole(
                of: grant, to: .external, on: project, confirmingEmail: "outsider@sitescope.test")
        }
        let after = try await appModel.grants(on: project)
        XCTAssertEqual(after.map(\.user_id.uuidString), [Server.member])
        XCTAssertEqual(after.map(\.role), [.member], "The right person keeps their role too")
    }

    func testRoomDimensionsTheDatabaseRefusesAreNotSaved() async throws {
        var room = try XCTUnwrap(appModel.rooms.first)
        for value in [0, -1, 10_000, Double.nan] {
            room.length = value
            await assertFails(with: "positive dimensions") { try await appModel.updateRoomDetails(room) }
        }
        XCTAssertNil(appModel.rooms.first?.length)
        XCTAssertEqual(appModel.waitingChanges, 0)
    }

    /// Two people use one phone. What waits for upload belongs to the one who made it: the other neither sees nor
    /// uploads it, and it is still there after signing in again.
    func testWaitingChangesBelongToTheirAccount() async throws {
        server.roomsOffline = true
        try await appModel.createRoom(in: XCTUnwrap(appModel.houses.first), name: "Cellar")
        await appModel.signOut()
        XCTAssertTrue(appModel.rooms.isEmpty)

        try await signIn("member")
        XCTAssertEqual(appModel.rooms.map(\.name), ["Kitchen"])
        XCTAssertEqual(appModel.waitingChanges, 0)
        await appModel.signOut()

        server.roomsOffline = false
        try await signIn("manager")
        XCTAssertEqual(appModel.rooms.map(\.name), ["Cellar", "Kitchen"])
        XCTAssertEqual(server.rows("rooms").count, 2, "And now it uploaded")
    }
}
