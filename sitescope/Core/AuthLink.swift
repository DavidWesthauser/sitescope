import Foundation

/// A link from a Supabase email (confirm the account, reset the password) that opened the app. Supabase checks the
/// email's token on its server and then sends the browser to `redirect` with the result in the fragment:
/// a session for the account, or an error such as an expired link.
public struct AuthLink: Equatable, Sendable {
    /// Where Supabase sends the browser after checking an email link. Registered as the app's URL scheme and in the
    /// project's allowed redirect URLs.
    public static let redirect = "sitescope://auth"

    public enum Kind: Equatable, Sendable {
        /// The email was confirmed (also an email change or a magic link): the person is signed in.
        case confirmed
        /// The person asked for a new password and is signed in to choose it.
        case recovery
    }

    public var kind: Kind
    public var accessToken: String
    public var refreshToken: String
    /// Seconds until the access token expires.
    public var expiresIn: Double?

    public enum Failure: Error, Equatable, Sendable {
        /// The link expired or was used already.
        case expired
        /// Anything else, with the server's description.
        case other(String)
    }

    /// The result of an opened URL: nil when it isn't an auth link, else the session or the failure.
    public static func parse(_ url: URL) -> Result<AuthLink, Failure>? {
        guard url.scheme == "sitescope", url.host == "auth" else { return nil }
        var values: [String: String] = [:]
        // Supabase puts the result in the fragment; errors can also come as query items.
        for part in [url.query, url.fragment].compactMap({ $0 }) {
            for item in URLComponents(string: "?" + part)?.queryItems ?? [] { values[item.name] = item.value ?? "" }
        }
        if let error = values["error_code"] ?? values["error"] {
            let description = values["error_description"]?.replacingOccurrences(of: "+", with: " ") ?? error
            let expired =
                error == "otp_expired" || description.localizedCaseInsensitiveContains("expired")
                || description.localizedCaseInsensitiveContains("invalid")
            return .failure(expired ? .expired : .other(description))
        }
        guard let access = values["access_token"], !access.isEmpty, let refresh = values["refresh_token"],
            !refresh.isEmpty
        else { return .failure(.other("The link didn’t contain a sign-in.")) }
        return .success(
            AuthLink(
                kind: values["type"] == "recovery" ? .recovery : .confirmed, accessToken: access, refreshToken: refresh,
                expiresIn: values["expires_in"].flatMap(Double.init)))
    }
}
