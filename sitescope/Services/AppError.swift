import Foundation

/// An error whose text is shown to the user, in their language when the String Catalog has it.
enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): text.localized
        }
    }
}

extension String {
    /// This text in the app's language, looked up in the String Catalog with the English text as the key; the text
    /// itself when there is no translation (for example when it contains a name or a number).
    var localized: String { LanguageOverride.bundle.localizedString(forKey: self, value: self, table: nil) }
}

/// The language chosen in the app (Settings > Language), or nil to follow the iPhone. SwiftUI texts follow it
/// through the root view's `locale`; plain strings through `bundle`. iOS also gets the choice (`AppleLanguages`),
/// so dates and system texts follow from the next launch, as with the per-app language in iOS Settings.
enum LanguageOverride {
    static let storageKey = "app.language"
    private static let systemKey = "AppleLanguages"

    static var code: String? {
        guard let code = UserDefaults.standard.string(forKey: storageKey), !code.isEmpty else { return nil }
        return code
    }
    static func set(_ code: String?) {
        let defaults = UserDefaults.standard
        defaults.set(code ?? "", forKey: storageKey)
        if let code { defaults.set([code], forKey: systemKey) } else { defaults.removeObject(forKey: systemKey) }
        cached = nil
    }
    private static var cached: (code: String?, bundle: Bundle)?
    private static let reopenKey = "app.language.reopen"
    /// Asks the next start of the project list to open Settings > Language again (after the redraw).
    static func requestReopen() { UserDefaults.standard.set(true, forKey: reopenKey) }
    /// True once after `requestReopen`.
    static func takeReopenRequest() -> Bool {
        guard UserDefaults.standard.bool(forKey: reopenKey) else { return false }
        UserDefaults.standard.removeObject(forKey: reopenKey)
        return true
    }
    /// The catalog's bundle for the chosen language; the main bundle when following the iPhone.
    static var bundle: Bundle {
        let code = code
        if let cached, cached.code == code { return cached.bundle }
        let bundle =
            code.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? .main
        cached = (code, bundle)
        return bundle
    }
}

extension DisplayName {
    /// The trimmed name, or an error the user can read.
    static func validated(_ value: String) throws -> String {
        guard let name = normalized(value) else {
            throw AppError.message("Use a name between 1 and \(maximumLength) characters.")
        }
        return name
    }
}
