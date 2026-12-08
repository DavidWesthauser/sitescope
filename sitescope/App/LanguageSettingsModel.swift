import Foundation
import Observation
import UIKit

/// The state behind the Language screen. iOS sets the language per app (Settings > sitescope > Language), which
/// restarts the app in it, so every text, date and error message changes at once. The app shows the languages it
/// has and the current one, and opens that settings page.
@MainActor @Observable final class LanguageSettingsModel {
    let languages: [AppLanguage]
    let current: AppLanguage?

    init(bundle: Bundle = .main, preferred: [String] = Locale.preferredLanguages) {
        let languages = AppLanguage.available(
            localizations: bundle.localizations, development: bundle.developmentLocalization ?? "en")
        self.languages = languages
        // The bundle already resolved the language it runs in; the preferred list is the fallback for tests.
        current =
            bundle.preferredLocalizations.first.flatMap { code in languages.first { $0.code == code } }
            ?? AppLanguage.current(in: languages, preferred: preferred)
    }

    /// The name of a language in the current one ("German" while in English), for the secondary line.
    func localizedName(of language: AppLanguage) -> String? {
        let name = Locale.current.localizedString(forLanguageCode: language.code)
        return name == language.nativeName ? nil : name
    }

    /// Whether choosing is possible: iOS only offers the per-app setting when there is more than one language.
    var canChange: Bool { languages.count > 1 }

    /// Opens this app's page in Settings, where Language is.
    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
