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
            let model = LanguageSettingsModel()
            XCTAssertEqual(model.languages.first?.code, "en")
            XCTAssertTrue(model.languages.contains { $0.code == "de" })
            XCTAssertTrue(model.canChange)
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
