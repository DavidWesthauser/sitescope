#if canImport(UIKit) && !canImport(sitescopeCore)
    import XCTest
    @testable import sitescope

    /// The app ships English and German, and texts shown as plain strings are found in the catalog too.
    @MainActor final class LocalizationTests: XCTestCase {
        func testChoosingALanguageAppliesToPlainTextsAndCanGoBack() {
            let model = LanguageSettingsViewModel(selection: nil, systemPreferred: ["en"])
            defer {
                model.select(nil)
                _ = LanguageOverride.takeReopenRequest()
            }
            XCTAssertEqual(model.current?.code, "en")
            model.select("de")
            XCTAssertEqual(model.selection, "de")
            XCTAssertEqual(model.current?.code, "de")
            XCTAssertEqual("Projects".localized, "Projekte")
            XCTAssertEqual(String(format: "Responsible: %@".localized, "Lea"), "Verantwortlich: Lea")
            model.select(nil)
            XCTAssertNil(LanguageOverride.code)
            XCTAssertEqual("Projects".localized, "Projects")
        }
    }
#endif
