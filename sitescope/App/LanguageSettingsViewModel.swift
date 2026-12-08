import Foundation
import Observation
import UIKit

/// The state behind the Language screen: the app's languages, the choice ("iPhone Language" or one language) and
/// what choosing does. A choice applies at once (`LanguageOverride`) and iOS keeps it for the next launch.
@MainActor @Observable final class LanguageSettingsViewModel {
    let languages: [AppLanguage]
    /// The chosen language code, or nil to follow the iPhone.
    private(set) var selection: String?
    /// The language the app shows now.
    var current: AppLanguage? {
        if let selection { return languages.first { $0.code == selection } }
        return AppLanguage.current(in: languages, preferred: systemPreferred)
    }
    private let systemPreferred: [String]

    init(bundle: Bundle = .main, selection: String? = LanguageOverride.code, systemPreferred: [String]? = nil) {
        languages = AppLanguage.available(
            localizations: bundle.localizations, development: bundle.developmentLocalization ?? "en")
        self.selection = selection
        // `AppleLanguages` holds the app's own choice once one is made; the device list is the global one.
        self.systemPreferred =
            systemPreferred
            ?? (UserDefaults(suiteName: UserDefaults.globalDomain)?.stringArray(forKey: "AppleLanguages")
                ?? Locale.preferredLanguages)
    }

    /// The name of a language in the language shown now ("German" while in English); nil when it is the same.
    func localizedName(of language: AppLanguage) -> String? {
        let locale = current.map { Locale(identifier: $0.code) } ?? .current
        let name = locale.localizedString(forLanguageCode: language.code)?.capitalized(with: locale)
        return name == language.nativeName ? nil : name
    }

    /// Chooses a language, or nil for the iPhone's; the whole app switches at once.
    func select(_ code: String?) {
        guard code != selection else { return }
        selection = code
        LanguageOverride.set(code)
        LanguageOverride.requestReopen()
        // The root view redraws in the new language when this stored value changes.
        UserDefaults.standard.set(code ?? "", forKey: LanguageOverride.storageKey)
    }
}
