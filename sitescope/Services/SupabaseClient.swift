import Foundation
import Security

struct User: Codable, Sendable {
    var id: UUID
    var email: String?
}
struct AuthSession: Codable, Sendable {
    var access_token: String
    var refresh_token: String
    var expires_at: Double?
    var user: User
}
struct Configuration {
    let url: URL
    let key: String
    static func load() throws -> Configuration {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
            let url = URL(string: raw), url.scheme == "https", url.host != nil,
            let key = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String,
            !key.isEmpty, !key.contains("YOUR_")
        else {
            throw AppError.message(
                "No server is configured. Add SUPABASE_URL and SUPABASE_ANON_KEY to Secrets.xcconfig (docs/BACKEND_SETUP.md)."
            )
        }
        return Configuration(url: url, key: key)
    }
}

/// No service-role key. Every request is subject to Supabase RLS.
@MainActor final class SupabaseClient {
    private let config: Configuration
    private let urlSession: URLSession
    private let persistSession: Bool
    private(set) var session: AuthSession?
    /// Shared in-flight refresh. Concurrent requests with an expired token await the same task,
    /// so the single-use refresh token is spent only once.
    private var refreshTask: Task<AuthSession, Error>?
    init(config: Configuration, urlSession: URLSession = .shared, persistSession: Bool = true) {
        self.config = config
        self.urlSession = urlSession
        self.persistSession = persistSession
        if persistSession { session = try? JSONDecoder().decode(AuthSession.self, from: Vault.read()) }
    }
    var user: User? { session?.user }
    private func raw(
        _ path: String, method: String = "GET", body: Data? = nil, token: String? = nil,
        contentType: String = "application/json", prefer: String? = nil, headers: [String: String] = [:]
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: config.url) else { throw AppError.message("Invalid server URL") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body
        request.setValue(config.key, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(prefer, forHTTPHeaderField: "Prefer")
        request.timeoutInterval = 60
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            // Storage answers 400 and puts the real status in the body ("statusCode": "403").
            let code =
                (object?["statusCode"] as? String).flatMap(Int.init) ?? (response as? HTTPURLResponse)?.statusCode ?? 0
            // The server's own text is readable; the status code only helps when there is none. A refusal by a
            // row-level security policy reads like a database internal, so it gets a plain sentence.
            let serverText =
                object?["msg"] as? String ?? object?["message"] as? String ?? object?["error_description"] as? String
            let message =
                serverText?.localizedCaseInsensitiveContains("row-level security") == true
                ? "You don’t have the rights for this here" : serverText ?? "The request failed (\(code))"
            // Only an expired session or missing rights is helped by refreshing; a wrong password is not.
            let hint = [401, 403].contains(code) ? " Refresh or sign in again if access expired." : ""
            let sentence = message.hasSuffix(".") ? message : message + "."
            throw HTTPFailure(status: code, message: sentence + hint)
        }
        return data
    }
    /// A signed-in REST or storage request; sync builds its conditional reads and writes on it.
    func send(_ method: String, _ path: String, body: Data? = nil, prefer: String? = nil) async throws -> Data {
        let access = try await token()
        return try await raw(path, method: method, body: body, token: access, prefer: prefer)
    }
    /// Email links come back to the app (`AuthLink.redirect`) instead of the project's site URL.
    private static let redirect =
        "redirect_to=" + (AuthLink.redirect.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")

    /// Sends Supabase's password reset email; its link opens the app to choose a new password.
    func requestPasswordReset(email: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["email": email])
        _ = try await raw("/auth/v1/recover?\(Self.redirect)", method: "POST", body: body)
    }
    func authenticate(email: String, password: String, register: Bool) async throws -> Bool {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let data = try await raw(
            register ? "/auth/v1/signup?\(Self.redirect)" : "/auth/v1/token?grant_type=password", method: "POST",
            body: body)
        if let result = try? JSONDecoder().decode(AuthSession.self, from: data) {
            try save(result)
            return true
        }
        if register { return false }
        throw AppError.message("The server returned an invalid authentication session.")
    }
    /// Signs in with the session from an email link (`AuthLink`): reads the account with its access token.
    func adopt(_ link: AuthLink) async throws {
        let data = try await raw("/auth/v1/user", token: link.accessToken)
        let user = try JSONDecoder().decode(User.self, from: data)
        try save(
            AuthSession(
                access_token: link.accessToken, refresh_token: link.refreshToken,
                expires_at: link.expiresIn.map { Date().timeIntervalSince1970 + $0 }, user: user))
    }
    /// Sets a new password for the signed-in account (after a password reset link).
    func updatePassword(_ password: String) async throws {
        let access = try await token()
        let body = try JSONSerialization.data(withJSONObject: ["password": password])
        _ = try await raw("/auth/v1/user", method: "PUT", body: body, token: access)
    }
    private func save(_ value: AuthSession) throws {
        if persistSession { try Vault.write(JSONEncoder().encode(value)) }
        session = value
    }
    /// Returns a usable access token, refreshing it when it expires within 90 seconds.
    /// Reuses an in-flight refresh instead of starting a second one.
    private func token() async throws -> String {
        guard let session else { throw AppError.message("Please sign in.") }
        if let expiry = session.expires_at, expiry > Date().timeIntervalSince1970 + 90 { return session.access_token }
        if let task = refreshTask { return try await task.value.access_token }
        let task = Task<AuthSession, Error> {
            let data = try await raw(
                "/auth/v1/token?grant_type=refresh_token", method: "POST",
                body: JSONSerialization.data(withJSONObject: ["refresh_token": session.refresh_token]))
            let value = try JSONDecoder().decode(AuthSession.self, from: data)
            try save(value)
            return value
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value.access_token
    }
    func signOut() async {
        if let access = try? await token() { _ = try? await raw("/auth/v1/logout", method: "POST", token: access) }
        if persistSession { Vault.delete() }
        session = nil
    }
    /// `select` is a PostgREST column list and may embed related rows, e.g. `*,user:profiles!user_id(display_name)`.
    func list<T: Decodable>(_ table: String, select: String = "*", query: String = "") async throws -> [T] {
        let access = try await token()
        return try JSONDecoder().decode(
            [T].self, from: await raw("/rest/v1/\(table)?select=\(select)\(query)", token: access))
    }
    func insert<T: Encodable>(_ table: String, value: T) async throws {
        let access = try await token()
        _ = try await raw(
            "/rest/v1/\(table)", method: "POST", body: JSONEncoder().encode(value), token: access,
            prefer: "return=minimal")
    }
    /// `key` is the primary key column; `profiles` uses `user_id`.
    func update<T: Encodable>(_ table: String, key: String = "id", id: UUID, value: T) async throws {
        let access = try await token()
        let data = try await raw(
            "/rest/v1/\(table)?\(key)=eq.\(id)", method: "PATCH", body: JSONEncoder().encode(value), token: access,
            prefer: "return=representation")
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !rows.isEmpty else {
            throw AppError.message("No record was updated. Your access may have changed; refresh.")
        }
    }
    func delete(_ table: String, id: UUID) async throws {
        let access = try await token()
        let data = try await raw(
            "/rest/v1/\(table)?id=eq.\(id)", method: "DELETE", token: access, prefer: "return=representation")
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !rows.isEmpty else {
            throw AppError.message("Nothing was deleted. Refresh your access.")
        }
    }
    func rpc(_ name: String, arguments: [String: String]) async throws {
        try await rpc(name, body: arguments)
    }
    func rpc<Body: Encodable>(_ name: String, body: Body) async throws {
        let access = try await token()
        _ = try await raw("/rest/v1/rpc/\(name)", method: "POST", body: JSONEncoder().encode(body), token: access)
    }
    /// An RPC that returns a value, such as `scope_level` (a number) or `is_admin` (a boolean).
    func rpc<Body: Encodable, Result: Decodable>(_ name: String, body: Body, returning: Result.Type) async throws
        -> Result
    {
        let access = try await token()
        let data = try await raw(
            "/rest/v1/rpc/\(name)", method: "POST", body: JSONEncoder().encode(body), token: access)
        return try JSONDecoder().decode(Result.self, from: data)
    }
    /// The bucket for scans, room content, drawings' photos and the images of projects, houses and rooms. The name is
    /// a placeholder until the bucket exists on the hosted project.
    static let bucket = "storage-bucket"
    /// `overwrite` replaces an existing file (used for the fixed-name project and house images only).
    func upload(path: String, data: Data, type: String, overwrite: Bool = false) async throws {
        let access = try await token()
        _ = try await raw(
            "/storage/v1/object/\(Self.bucket)/\(path)", method: "POST", body: data, token: access, contentType: type,
            headers: overwrite ? ["x-upsert": "true"] : [:])
    }
    /// Removes one file from the storage-bucket.
    func deleteFile(path: String) async throws {
        let access = try await token()
        _ = try await raw("/storage/v1/object/\(Self.bucket)/\(path)", method: "DELETE", token: access)
    }
    func download(path: String) async throws -> Data {
        let access = try await token()
        let data = try await raw("/storage/v1/object/authenticated/\(Self.bucket)/\(path)", token: access)
        guard data.count <= 100_000_000 else { throw AppError.message("Room file exceeds the 100 MB safety limit.") }
        return data
    }
}

/// The server answered, but not with success. `status` tells sync a conflict (409) from a refusal.
struct HTTPFailure: LocalizedError, Equatable {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

enum Vault {
    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "sitescope.auth",
            kSecAttrAccount as String: "session",
        ]
    }
    static func read() throws -> Data {
        var query = base
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data else { throw AppError.message("No saved login") }
        return data
    }
    /// Stored with `WhenUnlockedThisDeviceOnly`: readable only while the device is unlocked and never synced to iCloud or other devices.
    static func write(_ data: Data) throws {
        var attributes: [String: Any] = [
            kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            attributes.merge(base) { a, _ in a }
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AppError.message("Could not securely save your login (\(status)).") }
    }
    static func delete() { SecItemDelete(base as CFDictionary) }
}
