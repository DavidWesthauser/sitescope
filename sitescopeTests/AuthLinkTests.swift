import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// Links from Supabase's confirmation and password emails, after Supabase sent the browser back to the app.
final class AuthLinkTests: XCTestCase {
    func testConfirmationSignsIn() throws {
        let url = try XCTUnwrap(
            URL(
                string:
                    "sitescope://auth#access_token=abc&expires_in=3600&refresh_token=def&token_type=bearer&type=signup")
        )
        guard case .success(let link) = AuthLink.parse(url) else { return XCTFail("Not parsed") }
        XCTAssertEqual(link.kind, .confirmed)
        XCTAssertEqual(link.accessToken, "abc")
        XCTAssertEqual(link.refreshToken, "def")
        XCTAssertEqual(link.expiresIn, 3600)
    }

    func testPasswordResetAsksForANewPassword() throws {
        let url = try XCTUnwrap(URL(string: "sitescope://auth#access_token=a&refresh_token=r&type=recovery"))
        guard case .success(let link) = AuthLink.parse(url) else { return XCTFail("Not parsed") }
        XCTAssertEqual(link.kind, .recovery)
    }

    func testExpiredOrUsedLinksSaySo() throws {
        let fragment = try XCTUnwrap(
            URL(
                string:
                    "sitescope://auth#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired"
            ))
        XCTAssertEqual(AuthLink.parse(fragment), .failure(.expired))
        let query = try XCTUnwrap(URL(string: "sitescope://auth?error=server_error&error_description=Database+down"))
        XCTAssertEqual(AuthLink.parse(query), .failure(.other("Database down")))
    }

    func testOtherURLsAreNotAuthLinks() throws {
        XCTAssertNil(AuthLink.parse(try XCTUnwrap(URL(string: "https://example.com/auth#access_token=a"))))
        XCTAssertNil(AuthLink.parse(try XCTUnwrap(URL(string: "sitescope://room/123"))))
    }
}
