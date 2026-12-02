import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// The permission table in docs/DATABASE_API.md, as the app reads it to show or hide controls.
final class AccessTests: XCTestCase {
    func testEachLevelUnlocksExactlyItsRowsOfThePermissionTable() {
        let none = AccessLevel.none
        XCTAssertFalse(none.canView || none.canContribute || none.canManage || none.isAdmin)

        let external = AccessLevel.external
        XCTAssertTrue(external.canView)
        XCTAssertFalse(external.canContribute, "Externals cannot create or edit rooms")

        let member = AccessLevel.member
        XCTAssertTrue(member.canContribute)
        XCTAssertFalse(member.canManage, "Members cannot delete rooms or grant access")

        let responsible = AccessLevel.responsible
        XCTAssertTrue(responsible.canManage)
        XCTAssertFalse(responsible.isAdmin, "Only admins hand over a project")

        XCTAssertTrue(AccessLevel.admin.canManage && AccessLevel.admin.isAdmin)
    }

    func testUnknownServerLevelGivesNoRights() {
        XCTAssertEqual(AccessLevel(serverValue: 7), AccessLevel.none)
        XCTAssertEqual(AccessLevel(serverValue: -1), AccessLevel.none)
        XCTAssertEqual(AccessLevel(serverValue: 2), .member)
    }

    /// A `rooms` row of today's hosted design (dimensions, no scan, T-029) still decodes; columns the
    /// app no longer uses are ignored and the coordinate system is tied to the room.
    func testDesignRoomRowDecodesWithoutARColumns() throws {
        let id = UUID()
        let row = Data(
            """
            {"id":"\(id)","house_id":"\(UUID())","project_id":"\(UUID())","name":"Kitchen","height":2.5,
             "length":4,"width":3.5,"area":14,"status":"in_progress","responsible_id":"\(UUID())",
             "created_by":"\(UUID())","created_by_org":null,"created_at":"2026-11-27T12:00:00Z"}
            """.utf8)
        let room = try JSONDecoder().decode(Room.self, from: row)
        XCTAssertEqual(room.status, .inProgress)
        XCTAssertEqual(room.area, 14)
        XCTAssertNil(room.map_path)
        XCTAssertEqual(room.coordinate_id, id, "Without a stored coordinate system the room id stays stable")
        XCTAssertNoThrow(try room.validate())
    }

    func testScopeListsOnlyGrantsMadeExactlyThere() {
        let project = Project(name: "Site")
        let house = House(project_id: project.id, name: "House A")
        func grant(house: UUID?, room: UUID?) -> AccessGrant {
            AccessGrant(
                id: UUID(), user_id: UUID(), role: .member, project_id: project.id, house_id: house, room_id: room,
                user: nil)
        }
        let onProject = grant(house: nil, room: nil)
        let onHouse = grant(house: house.id, room: nil)
        XCTAssertTrue(AccessScope.project(project).contains(onProject))
        XCTAssertFalse(AccessScope.project(project).contains(onHouse))
        XCTAssertTrue(AccessScope.house(project, house).contains(onHouse))
    }

    func testDescriptionIsTrimmedEmptyIsNoneAndTooLongIsRefused() {
        XCTAssertEqual(DescriptionText.normalized("  Tiles first \n"), .some("Tiles first"))
        XCTAssertEqual(DescriptionText.normalized("   "), .some(nil), "An empty description is stored as null")
        let tooLong = String(repeating: "a", count: DescriptionText.maximumLength + 1)
        XCTAssertTrue(DescriptionText.normalized(tooLong) == nil, "Longer descriptions are refused")
    }

    private func comment(_ id: UUID = UUID(), by author: UUID = UUID(), parent: UUID? = nil, at seconds: Double)
        -> Comment
    {
        Comment(
            id: id, author_id: author, project_id: UUID(), parent_id: parent, body: "Text",
            created_at: Date(timeIntervalSince1970: seconds))
    }

    func testCommentRowFromTheDatabaseDecodesWithAuthorAndTime() throws {
        let row = Data(
            """
            {"id":"\(UUID())","author_id":"\(UUID())","project_id":"\(UUID())","house_id":null,"room_id":null,
             "parent_id":null,"body":"Tiles first","image_path":null,"audio_path":null,"is_hidden":false,
             "hidden_by":null,"hidden_at":null,"created_at":"2026-12-02T10:15:30.123456+00:00",
             "author":{"display_name":"westhaud"}}
            """.utf8)
        let decoded = try JSONDecoder().decode(Comment.self, from: row)
        XCTAssertEqual(decoded.body, "Tiles first")
        XCTAssertEqual(decoded.author?.display_name, "westhaud")
    }

    func testRepliesAreGroupedUnderTheirTopLevelCommentOldestFirst() {
        let first = comment(at: 1)
        let second = comment(at: 2)
        let reply = comment(parent: first.id, at: 3)
        let replyToReply = comment(parent: reply.id, at: 4)
        let threads = CommentRules.threads([replyToReply, second, reply, first])
        XCTAssertEqual(threads.map(\.comment.id), [first.id, second.id])
        XCTAssertEqual(threads[0].replies.map(\.id), [reply.id, replyToReply.id])
    }

    func testReplyWhoseParentIsHiddenStillShows() {
        let orphan = comment(parent: UUID(), at: 1)
        XCTAssertEqual(CommentRules.threads([orphan]).map(\.comment.id), [orphan.id])
    }

    /// The same rules as `comment_insert` and `comment_delete`.
    func testViewersCommentAuthorsDeleteTheirOwnResponsibleDeletesAny() {
        let me = UUID()
        let mine = comment(by: me, at: 1)
        let theirs = comment(at: 2)
        XCTAssertTrue(CommentRules.canWrite(level: .external))
        XCTAssertFalse(CommentRules.canWrite(level: .none))
        XCTAssertTrue(CommentRules.canDelete(mine, by: me, level: .external))
        XCTAssertFalse(CommentRules.canDelete(theirs, by: me, level: .member))
        XCTAssertTrue(CommentRules.canDelete(theirs, by: me, level: .responsible))
    }

    func testCommentTextIsTrimmedAndLimitedLikeTheDatabase() {
        XCTAssertEqual(CommentRules.normalized("  Hi \n"), "Hi")
        XCTAssertNil(CommentRules.normalized("   "))
        XCTAssertNil(CommentRules.normalized(String(repeating: "a", count: CommentRules.maximumLength + 1)))
    }
}
