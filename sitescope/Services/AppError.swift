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
    var localized: String { Bundle.main.localizedString(forKey: self, value: self, table: nil) }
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
