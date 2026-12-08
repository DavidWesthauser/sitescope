#if canImport(UIKit) && !canImport(sitescopeCore)
    import XCTest
    @testable import sitescope

    /// The app ships English and German, and texts shown as plain strings are found in the catalog too.
    @MainActor final class LocalizationTests: XCTestCase {
        private func german() throws -> Bundle {
            let path = try XCTUnwrap(Bundle.main.path(forResource: "de", ofType: "lproj"), "No German localization")
            return try XCTUnwrap(Bundle(path: path))
        }

        func testTheAppHasEnglishAndGerman() {
            XCTAssertTrue(Set(Bundle.main.localizations).isSuperset(of: ["en", "de"]))
            let model = LanguageSettingsViewModel()
            XCTAssertEqual(model.languages.first?.code, "en")
            XCTAssertTrue(model.languages.contains { $0.code == "de" })
        }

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

        func testSwiftUIAndPlainTextsAreTranslated() throws {
            let bundle = try german()
            func de(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
            XCTAssertEqual(de("Projects"), "Projekte")
            // A plain-string error and an AR hint, shown through `.localized`.
            XCTAssertEqual(de("The email or password is wrong."), "E-Mail-Adresse oder Passwort ist falsch.")
            XCTAssertEqual(de("Turn left"), "Nach links drehen")
            XCTAssertEqual(String(format: de("%lld rooms"), 3), "3 Räume")
            let permission = bundle.localizedString(
                forKey: "NSMicrophoneUsageDescription", value: nil, table: "InfoPlist")
            XCTAssertTrue(permission.hasPrefix("sitescope nimmt"))
        }
    }
#endif
