import XCTest

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.handler!(request)
            client?.urlProtocol(
                self,
                didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!,
                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
/// What the stub saw; requests arrive on other threads.
final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    var entries: [String] { lock.withLock { list } }
    func add(_ entry: String) { lock.withLock { list.append(entry) } }
}
@MainActor final class SupabaseClientTests: XCTestCase {
    func backend(_ handler: @escaping (URLRequest) throws -> (Int, Data)) -> SupabaseClient {
        StubProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return SupabaseClient(
            config: Configuration(url: URL(string: "https://fixture.invalid")!, key: "public-fixture"),
            urlSession: URLSession(configuration: config), persistSession: false)
    }
    func authData() throws -> Data {
        try JSONEncoder().encode(
            AuthSession(
                access_token: "fixture-access", refresh_token: "fixture-refresh",
                expires_at: Date().timeIntervalSince1970 + 3600, user: User(id: UUID(), email: "fixture@example.test")))
    }
    /// Signs in through the stub and returns a remote store on the same backend.
    func signedIn(_ handler: @escaping (URLRequest) throws -> (Int, Data)) async throws -> SupabaseService {
        let auth = try authData()
        let backend = backend { request in
            request.url!.path.contains("/auth/") ? (200, auth) : try handler(request)
        }
        _ = try await backend.authenticate(email: "fixture@example.test", password: "password", register: false)
        return SupabaseService(backend: backend)
    }

    func testSignedInReadsSendKeyAndTokenAndReturnRows() async throws {
        let id = UUID()
        let remote = try await signedIn { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-access")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "public-fixture")
            return (200, Data(#"[{"id":"\#(id)","name":"Site","revision":4}]"#.utf8))
        }
        let rows = try await remote.fetchAll(.project)
        XCTAssertEqual(rows.first?["name"], .string("Site"))
        XCTAssertEqual(rows.first?["revision"]?.integer, 4)
    }
    /// The server accepts a refresh token once. If every request of a sync refreshed on its own, all but the first
    /// would fail and sign the user out.
    func testExpiredLoginIsRefreshedOnceForSimultaneousRequests() async throws {
        func session(_ token: String, expiresIn seconds: Double) throws -> Data {
            try JSONEncoder().encode(
                AuthSession(
                    access_token: token, refresh_token: "once", expires_at: Date().timeIntervalSince1970 + seconds,
                    user: User(id: UUID(), email: "fixture@example.test")))
        }
        let expired = try session("expired", expiresIn: -10)
        let fresh = try session("fresh", expiresIn: 3600)
        let log = RequestLog()
        let backend = backend { request in
            if request.url!.path.contains("/auth/") {
                let refresh = request.url!.query == "grant_type=refresh_token"
                if refresh { log.add("refresh") }
                return (200, refresh ? fresh : expired)
            }
            log.add(request.value(forHTTPHeaderField: "Authorization") ?? "none")
            return (200, Data("[]".utf8))
        }
        _ = try await backend.authenticate(email: "fixture@example.test", password: "password", register: false)
        let remote = SupabaseService(backend: backend)
        async let projects = remote.fetchAll(.project)
        async let houses = remote.fetchAll(.house)
        async let rooms = remote.fetchAll(.room)
        _ = try await (projects, houses, rooms)
        XCTAssertEqual(log.entries.filter { $0 == "refresh" }.count, 1)
        XCTAssertEqual(log.entries.filter { $0 == "Bearer fresh" }.count, 3)
    }
    func testUnconfirmedRegistrationDoesNotCreateLogin() async throws {
        let backend = backend { _ in (200, Data("{\"user\":{}}".utf8)) }
        let active = try await backend.authenticate(email: "new@example.test", password: "password", register: true)
        XCTAssertFalse(active)
        XCTAssertNil(backend.user)
    }
    /// Confirmation and reset emails send the browser back to the app, not to the project's localhost site URL.
    func testEmailLinksComeBackToTheApp() async throws {
        var urls: [URL] = []
        let backend = backend { request in
            urls.append(request.url!)
            return (200, Data("{}".utf8))
        }
        _ = try await backend.authenticate(email: "new@example.test", password: "password", register: true)
        try await backend.requestPasswordReset(email: "new@example.test")
        XCTAssertEqual(urls.map(\.path), ["/auth/v1/signup", "/auth/v1/recover"])
        for url in urls {
            XCTAssertEqual(
                URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "sitescope://auth")
        }
    }
    /// An email link signs in: the account is read with the link's token, then a new password can be set.
    func testResetLinkSignsInAndSetsANewPassword() async throws {
        let id = UUID()
        var requests: [(method: String, path: String, auth: String?)] = []
        let backend = backend { request in
            requests.append(
                (request.httpMethod ?? "", request.url!.path, request.value(forHTTPHeaderField: "Authorization")))
            return (200, Data(#"{"id":"\#(id.uuidString)","email":"a@example.test"}"#.utf8))
        }
        let link = try XCTUnwrap(
            AuthLink.parse(
                URL(string: "sitescope://auth#access_token=tok&refresh_token=ref&expires_in=3600&type=recovery")!))
        guard case .success(let session) = link else { return XCTFail("Not a session") }
        try await backend.adopt(session)
        XCTAssertEqual(backend.user?.id, id)
        try await backend.updatePassword("new-secret")
        XCTAssertEqual(requests.map(\.method), ["GET", "PUT"])
        XCTAssertEqual(requests.map(\.path), ["/auth/v1/user", "/auth/v1/user"])
        XCTAssertEqual(requests.map(\.auth), ["Bearer tok", "Bearer tok"])
    }
    /// The server's own sentence is English; the app says it in its language.
    func testReusingTheOldPasswordIsExplained() async throws {
        let auth = try authData()
        let backend = backend { request in
            request.httpMethod == "PUT"
                ? (422, Data(#"{"msg":"New password should be different from the old password."}"#.utf8)) : (200, auth)
        }
        let appModel = AppViewModel(
            dataRoot: AppViewModelTests.temporaryFile().deletingLastPathComponent(),
            server: .init(backend: backend, remote: nil))
        _ = try await appModel.signIn(email: "fixture@example.test", password: "password", register: false)
        do {
            try await appModel.setNewPassword("password")
            XCTFail("The old password was accepted")
        } catch {
            XCTAssertEqual(error.localizedDescription, "This is already your password. Choose a different one.")
        }
    }
    /// Sync tells a conflict from a refusal by the status, and shows the server's own text.
    func testRefusalCarriesStatusAndReadableText() async throws {
        let remote = try await signedIn { _ in (403, Data(#"{"message":"Access denied"}"#.utf8)) }
        do {
            _ = try await remote.fetchAll(.room)
            XCTFail("Expected a refusal")
        } catch let failure as HTTPFailure {
            XCTAssertEqual(failure.status, 403)
            XCTAssertTrue(failure.message.hasPrefix("Access denied."))
        }
    }
    /// A room write names the `changes_count` value it is based on and sets the next one; no row back means someone
    /// else saved the room meanwhile.
    func testConditionalRoomUpdateNamesChangesCountAndReportsConflict() async throws {
        var query: String?
        var body: [String: Any]?
        let remote = try await signedIn { request in
            query = request.url!.query
            body = try JSONSerialization.jsonObject(with: request.bodyStreamData()) as? [String: Any]
            return (200, Data("[]".utf8))
        }
        let row = try await remote.updateRoom(UUID(), revision: 3, ["status": .string("built")])
        XCTAssertNil(row, "No row back means the revision no longer matched")
        XCTAssertTrue(query?.contains("changes_count=eq.3") == true)
        XCTAssertEqual(body?[RoomColumns.changesCount] as? Double, 4)
        XCTAssertEqual(body?["status"] as? String, "built")
    }
    /// `changes_count` is nullable: the first update of a room also matches a room whose counter is still null.
    func testFirstRoomUpdateAlsoMatchesANullChangesCount() async throws {
        var query: String?
        let remote = try await signedIn { request in
            query = request.url!.query
            return (200, Data("[]".utf8))
        }
        _ = try await remote.updateRoom(UUID(), revision: 0, ["status": .string("built")])
        XCTAssertTrue(query?.contains("or=(changes_count.eq.0,changes_count.is.null)") == true)
    }
    /// Project comments are only those made on the project itself; a new comment names its place, its id and its
    /// files; the author and time come from the database.
    func testProjectCommentsQueryAndNewCommentBody() async throws {
        var requests: [(query: String?, body: [String: Any]?)] = []
        let remote = try await signedIn { request in
            let body = try? JSONSerialization.jsonObject(with: request.bodyStreamData()) as? [String: Any]
            requests.append((request.url!.query, body))
            return (200, Data("[]".utf8))
        }
        let scope = AccessScope.project(Project(name: "Site"))
        _ = try await remote.comments(on: scope)
        let id = UUID()
        try await remote.addComment(
            id: id, body: "Tiles first", imagePath: "p/comment-x.jpg", audioPath: nil, on: scope, replyingTo: nil)
        let query = try XCTUnwrap(requests.first?.query)
        XCTAssertTrue(query.contains("house_id=is.null") && query.contains("room_id=is.null"))
        XCTAssertTrue(query.contains("profiles!comments_author_id_fkey"))
        let body = try XCTUnwrap(requests.last?.body)
        XCTAssertEqual(body["body"] as? String, "Tiles first")
        XCTAssertTrue(body["house_id"] is NSNull, "A project comment has no house")
        XCTAssertNil(body["author_id"], "The database sets the author")
        XCTAssertEqual(body["id"] as? String, id.uuidString.lowercased(), "Files are named after the comment id")
        XCTAssertEqual(body["image_path"] as? String, "p/comment-x.jpg")
        XCTAssertTrue(body["audio_path"] is NSNull)
    }
    /// Storage answers 400 with the real status in the body; a policy refusal becomes a plain sentence.
    func testStorageRefusalKeepsItsRealStatusAndReadsPlainly() async throws {
        let body =
            #"{"statusCode":"403","error":"Unauthorized","message":"new row violates row-level security policy"}"#
        let remote = try await signedIn { _ in (400, Data(body.utf8)) }
        do {
            try await remote.upload(path: "p/h/r/image.jpg", data: Data([1]), type: "image/jpeg", overwrite: true)
            XCTFail("The upload was refused")
        } catch let failure as HTTPFailure {
            XCTAssertEqual(failure.status, 403)
            XCTAssertTrue(failure.message.hasPrefix("You don’t have the rights for this here."))
        }
    }
    /// A file that is not in the storage-bucket is "no file", not an error: rooms without content are normal.
    func testMissingFileIsNoFile() async throws {
        let remote = try await signedIn { _ in (400, Data(#"{"message":"Object not found"}"#.utf8)) }
        let data = try await remote.download(path: "p/h/r/room-1.json")
        XCTAssertNil(data)
    }
    /// `scope_level` has no default arguments in the design, so `h` and `r` are sent as explicit nulls.
    func testScopeLevelSendsEveryArgumentAndReadsTheLevel() async throws {
        let project = Project(name: "Site")
        var body: [String: Any]?
        let remote = try await signedIn { request in
            XCTAssertEqual(request.url!.path, "/rest/v1/rpc/scope_level")
            body = try JSONSerialization.jsonObject(with: request.bodyStreamData()) as? [String: Any]
            return (200, Data("3".utf8))
        }
        let level = try await remote.level(on: .project(project))
        XCTAssertEqual(level, .responsible)
        let sent = try XCTUnwrap(body)
        XCTAssertEqual(sent["p"] as? String, project.id.uuidString)
        XCTAssertTrue(sent["h"] is NSNull)
        XCTAssertTrue(sent["r"] is NSNull)
    }
    /// Grants on a project are the rows without house and room; names come from the user's profile.
    func testProjectGrantsAskForTheProjectScopeOnly() async throws {
        let project = Project(name: "Site")
        var query: String?
        let remote = try await signedIn { request in
            query = request.url!.query
            return (
                200,
                Data(
                    """
                    [{"id":"\(UUID())","user_id":"\(UUID())","role":"external","project_id":"\(project.id)",
                      "house_id":null,"room_id":null,"user":{"display_name":"Anna"}}]
                    """.utf8)
            )
        }
        let grants = try await remote.grants(on: .project(project))
        XCTAssertEqual(grants.map(\.role), [.external])
        XCTAssertEqual(grants.first?.user?.display_name, "Anna")
        let text = try XCTUnwrap(query?.removingPercentEncoding)
        XCTAssertTrue(text.contains("house_id=is.null"))
        XCTAssertTrue(text.contains("room_id=is.null"))
        XCTAssertTrue(text.contains("profiles!access_grants_user_id_fkey(display_name)"))
    }
    /// Files are never overwritten, so one that arrived before the app stopped counts as uploaded on retry.
    func testUploadOfAnExistingFileCountsAsDone() async throws {
        let remote = try await signedIn { _ in (409, Data(#"{"message":"The resource already exists"}"#.utf8)) }
        try await remote.upload(
            path: "p/h/r/scan.worldmap", data: Data([1, 2, 3]), type: "application/octet-stream", overwrite: false)
    }

}

extension URLRequest {
    /// URLProtocol hands over the body as a stream, not `httpBody`.
    func bodyStreamData() -> Data {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
