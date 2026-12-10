import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// Comment photos and voice messages: where they are stored and when a comment can be posted.
final class CommentAttachmentTests: XCTestCase {
    /// The database only lets viewers upload names matching `is_comment_file`; this is the same pattern.
    private let databasePattern =
        "(^|/)comment-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.(jpg|m4a)$"

    func testFilesSitInThePlaceFolderWithTheNameTheDatabaseAllows() throws {
        let project = Project(name: "P")
        let house = House(id: UUID(), project_id: project.id, name: "H")
        let room = Room(project_id: project.id, house_id: house.id, name: "R")
        let comment = UUID()
        let scopes: [AccessScope] = [.project(project), .house(project, house), .room(project, house, room)]
        for scope in scopes {
            for kind in [CommentAttachment.photo, .voice] {
                let path = StoragePaths.commentFile(scope, comment: comment, kind: kind)
                XCTAssertTrue(path.hasPrefix(StoragePaths.folder(of: scope) + "/"), path)
                XCTAssertNotNil(path.range(of: databasePattern, options: .regularExpression), path)
            }
        }
        XCTAssertEqual(
            StoragePaths.commentFile(.room(project, house, room), comment: comment, kind: .voice),
            "\(StoragePaths.room(room))/comment-\(comment.uuidString.lowercased()).m4a")
    }

    func testACommentNeedsTextOrAnAttachment() {
        XCTAssertFalse(CommentRules.canPost("  ", hasAttachment: false))
        XCTAssertTrue(CommentRules.canPost("  ", hasAttachment: true))
        XCTAssertTrue(CommentRules.canPost("Hallo", hasAttachment: false))
        let tooLong = String(repeating: "a", count: CommentRules.maximumLength + 1)
        XCTAssertFalse(CommentRules.canPost(tooLong, hasAttachment: true))
    }
}
