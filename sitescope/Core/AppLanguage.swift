import Foundation

/// A language the app is translated into. iOS picks the one the app runs in from the user's per-app or device
/// language; this only describes the choice.
public struct AppLanguage: Identifiable, Equatable, Sendable {
    /// The language code of the localization, such as "en" or "de".
    public let code: String
    public var id: String { code }
    /// The name in the language itself, as Settings lists it ("English", "Deutsch").
    public var nativeName: String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forLanguageCode: code).map { $0.capitalized(with: locale) } ?? code
    }

    public init(code: String) { self.code = code }

    /// The app's languages from its bundle localizations, without "Base", the development language first, the rest
    /// by name.
    public static func available(localizations: [String], development: String = "en") -> [AppLanguage] {
        var seen = Set<String>()
        let codes = localizations.filter { $0 != "Base" && seen.insert($0).inserted }
        return codes.map(AppLanguage.init(code:)).sorted {
            if $0.code == development { return true }
            if $1.code == development { return false }
            return $0.nativeName.localizedCompare($1.nativeName) == .orderedAscending
        }
    }

    /// The language the app runs in for these preferred languages (most preferred first), as iOS resolves it:
    /// the first preferred language the app has, else the development language.
    public static func current(in languages: [AppLanguage], preferred: [String]) -> AppLanguage? {
        let codes = languages.map(\.code)
        guard let code = Bundle.preferredLocalizations(from: codes, forPreferences: preferred).first else {
            return languages.first
        }
        return languages.first { $0.code == code }
    }
}
