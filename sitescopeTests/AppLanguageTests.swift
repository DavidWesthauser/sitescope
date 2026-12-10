import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

final class AppLanguageTests: XCTestCase {

    func testCurrentFollowsThePreferredLanguagesAndFallsBack() {
        let languages = AppLanguage.available(localizations: ["en", "de"])
        XCTAssertEqual(AppLanguage.current(in: languages, preferred: ["de-DE", "en"])?.code, "de")
        XCTAssertEqual(AppLanguage.current(in: languages, preferred: ["en-GB"])?.code, "en")
        // A language the app doesn't have falls back to the next preferred one.
        XCTAssertEqual(AppLanguage.current(in: languages, preferred: ["fr-FR", "de"])?.code, "de")
    }
}
