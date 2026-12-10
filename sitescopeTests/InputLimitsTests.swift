import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// The edges of what people may type. The database has the same limits; a different one here would let people write
/// something that then fails to upload.
final class InputLimitsTests: XCTestCase {
    private func text(_ length: Int) -> String { String(repeating: "a", count: length) }

    func testNames() {
        XCTAssertNil(DisplayName.normalized(""))
        XCTAssertNil(DisplayName.normalized(" \n\t "), "Only spaces is no name")
        XCTAssertEqual(DisplayName.normalized("  Kitchen \n"), "Kitchen")
        XCTAssertEqual(DisplayName.normalized(text(120)), text(120))
        XCTAssertNil(DisplayName.normalized(text(121)))
        XCTAssertNotNil(DisplayName.normalized(" " + text(120) + " "), "Spaces around it do not count")
    }
    func testDescriptions() {
        XCTAssertEqual(DescriptionText.normalized("   "), .some(nil), "An empty description is stored as null")
        XCTAssertEqual(DescriptionText.normalized(text(4000)), .some(text(4000)))
        XCTAssertTrue(DescriptionText.normalized(text(4001)) == nil)
    }
    func testComments() {
        XCTAssertNil(CommentRules.normalized("   "))
        XCTAssertNotNil(CommentRules.normalized(text(2000)))
        XCTAssertNil(CommentRules.normalized(text(2001)))
    }
}
