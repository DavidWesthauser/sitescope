#if DEBUG
    import Foundation

    /// Supabase in memory, for tests: it answers the app's HTTP requests, so everything above the network runs for
    /// real (sign-in, sync, storage on the phone, screens) without an account, a key or the internet.
    /// The accounts and records are those of `supabase/seed.sql`. Only in Debug builds.
    ///
    /// It imitates the access rules just far enough for the screens. That the real database enforces them is tested
    /// in `supabase/tests/`, never here.
    final class FakeSupabase: URLProtocol {
        /// Launch arguments of the UI tests.
        static let launchArgument = "-fakeServer"
        static let resetArgument = "-fakeServerReset"
        static let roomsOfflineArgument = "-fakeServerRoomsOffline"

        static let password = "sitescope-local-2026!"
        static let state = State()

        /// A client and service that talk to the fake. The login is never saved, so a real one stays untouched.
        @MainActor static func server() -> AppViewModel.Server {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [FakeSupabase.self]
            let backend = SupabaseClient(
                config: Configuration(url: URL(string: "https://fake.invalid")!, key: "fake"),
                urlSession: URLSession(configuration: configuration), persistSession: false)
            return AppViewModel.Server(backend: backend, remote: SupabaseService(backend: backend))
        }

        /// The view model for a UI test, or nil when the app was started normally. The phone's files stay between
        /// launches until `resetArgument`, so a test can relaunch the app.
        @MainActor static func viewModel(arguments: [String]) -> AppViewModel? {
            guard arguments.contains(launchArgument) else { return nil }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("fake-server", isDirectory: true)
            if arguments.contains(resetArgument) { try? FileManager.default.removeItem(at: root) }
            state.roomsOffline = arguments.contains(roomsOfflineArgument)
            return AppViewModel(dataRoot: root, server: server())
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            do {
                let (status, data) = try Self.state.answer(request)
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    extension FakeSupabase {
        typealias Row = [String: Any]

        private struct Refusal: Error {
            let status: Int
            let message: String
            static let rights = Refusal(status: 403, message: "new row violates row-level security policy")
        }

        /// The database and the files. `@unchecked Sendable`: every access holds `lock`.
        final class State: @unchecked Sendable {
            static let manager = "11111111-1111-1111-1111-111111111111"
            static let member = "22222222-2222-2222-2222-222222222222"
            static let viewer = "33333333-3333-3333-3333-333333333333"
            static let outsider = "44444444-4444-4444-4444-444444444444"
            static let project = "aaaaaaaa-0000-0000-0000-000000000001"
            static let house = "bbbbbbbb-0000-0000-0000-000000000001"
            static let kitchen = "cccccccc-0000-0000-0000-000000000001"

            private let lock = NSLock()
            private var tables: [String: [Row]] = [:]
            private var files: [String: Data] = [:]
            private var isOffline = false
            private var areRoomsOffline = false

            init() { seed() }

            /// No request gets through.
            var offline: Bool {
                get { lock.withLock { isOffline } }
                set { lock.withLock { isOffline = newValue } }
            }
            /// Rooms can't be uploaded, as when the connection drops after signing in.
            var roomsOffline: Bool {
                get { lock.withLock { areRoomsOffline } }
                set { lock.withLock { areRoomsOffline = newValue } }
            }
            func reset() { lock.withLock { seed() } }
            func rows(_ table: String) -> [Row] { lock.withLock { tables[table] ?? [] } }
            /// A change made on another device.
            func change(_ table: String, id: String, _ fields: Row) {
                _ = lock.withLock { update(table, where: { $0["id"] as? String == id }, fields) }
            }

            private func seed() {
                isOffline = false
                areRoomsOffline = false
                files = [:]
                let place: Row = ["project_id": Self.project, "house_id": Self.house]
                tables = [
                    "profiles": [
                        ["user_id": Self.manager, "display_name": "Manager", "is_active": true],
                        ["user_id": Self.member, "display_name": "Member", "is_active": true],
                        ["user_id": Self.viewer, "display_name": "Viewer", "is_active": true],
                        ["user_id": Self.outsider, "display_name": "Outsider", "is_active": true],
                    ],
                    "projects": [["id": Self.project, "name": "Demo project", "responsible_id": Self.manager]],
                    "houses": [
                        [
                            "id": Self.house, "project_id": Self.project, "name": "Main building",
                            "responsible_id": Self.manager,
                        ]
                    ],
                    "rooms": [
                        place.merging(
                            [
                                "id": Self.kitchen, "name": "Kitchen", "status": "in_progress", "changes_count": 0,
                                "responsible_id": Self.manager,
                            ], uniquingKeysWith: { $1 })
                    ],
                    "access_grants": [
                        grant(user: Self.member, role: "member", ["p": Self.project]),
                        grant(user: Self.viewer, role: "external", ["p": Self.project, "h": Self.house]),
                    ],
                ]
            }

            // MARK: Requests

            func answer(_ request: URLRequest) throws -> (Int, Data) {
                let body = request.bodyData()
                return try lock.withLock {
                    let url = request.url!
                    let path = url.path.split(separator: "/").map(String.init)
                    let method = request.httpMethod ?? "GET"
                    if isOffline || (areRoomsOffline && path.last == "rooms" && method != "GET") {
                        throw URLError(.notConnectedToInternet)
                    }
                    let user =
                        request.value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(
                            of: "Bearer ", with: "")
                        ?? ""
                    let query =
                        URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems ?? []
                    do {
                        let result: Any
                        switch path.first {
                        case "auth": result = try auth(path.last ?? "", object(body))
                        case "storage":
                            return try storage(
                                method, path, body, overwrite: request.value(forHTTPHeaderField: "x-upsert"))
                        default:
                            result =
                                path.contains("rpc")
                                ? try rpc(path.last ?? "", object(body), user)
                                : try rest(method, path.last ?? "", query, object(body), user)
                        }
                        return (200, try JSONSerialization.data(withJSONObject: result, options: .fragmentsAllowed))
                    } catch let refusal as Refusal {
                        return (
                            refusal.status, try JSONSerialization.data(withJSONObject: ["message": refusal.message])
                        )
                    }
                }
            }

            /// The body with lowercase ids, as Postgres stores them.
            private func object(_ body: Data) -> Row {
                let fields = (try? JSONSerialization.jsonObject(with: body)) as? Row ?? [:]
                return fields.mapValues { value in
                    (value as? String).flatMap(UUID.init(uuidString:))?.uuidString.lowercased() ?? value
                }
            }

            private func auth(_ action: String, _ body: Row) throws -> Any {
                guard action == "token" else { return Row() }
                let email = body["email"] as? String ?? ""
                guard body["password"] as? String == FakeSupabase.password, let id = account(email) else {
                    throw Refusal(status: 400, message: "Invalid login credentials")
                }
                return [
                    "access_token": id, "refresh_token": "refresh",
                    "expires_at": Date().timeIntervalSince1970 + 3600, "user": ["id": id, "email": email],
                ] as Row
            }
            /// "manager@sitescope.test" is the profile "Manager".
            private func account(_ email: String) -> String? {
                tables["profiles"]?.first {
                    "\($0["display_name"] as? String ?? "")@sitescope.test".lowercased() == email.lowercased()
                }?["user_id"] as? String
            }

            private func rest(_ method: String, _ table: String, _ query: [URLQueryItem], _ body: Row, _ user: String)
                throws -> Any
            {
                let matches: (Row) -> Bool = { row in query.allSatisfy { self.matches($0, row) } }
                switch method {
                case "POST":
                    let row = try new(table, body, user)
                    tables[table, default: []].append(row)
                    return [row]
                case "PATCH":
                    return update(table, where: { matches($0) && self.canChange(table, $0, user) }, body)
                case "DELETE":
                    let gone = (tables[table] ?? []).filter { matches($0) && canDelete(table, $0, user) }
                    for id in gone.compactMap({ $0["id"] as? String }) {
                        let parent = ["projects": "project_id", "houses": "house_id", "rooms": "room_id"][table]
                        for name in Array(tables.keys) {
                            tables[name]?.removeAll { row in
                                if name == table && row["id"] as? String == id { return true }
                                return parent.map { row[$0] as? String == id } ?? false
                            }
                        }
                    }
                    return gone
                default:
                    return (tables[table] ?? []).filter { matches($0) && canSee(table, $0, user) }.map(embedded)
                }
            }

            private func matches(_ item: URLQueryItem, _ row: Row) -> Bool {
                let value = item.value ?? ""
                switch item.name {
                case "select", "order": return true
                // The only `or` the app sends: a room that was never changed counts as 0 or null.
                case "or": return (row["changes_count"] as? Int ?? 0) == 0
                default:
                    let field = row[item.name]
                    if value == "is.null" { return field == nil || field is NSNull }
                    let text = (field as? NSNumber).map { "\($0.intValue)" } ?? field as? String ?? ""
                    return value.lowercased() == "eq.\(text)".lowercased()
                }
            }

            @discardableResult private func update(_ table: String, where matches: (Row) -> Bool, _ fields: Row)
                -> [Row]
            {
                var changed: [Row] = []
                for index in (tables[table] ?? []).indices where matches(tables[table]![index]) {
                    tables[table]![index].merge(fields) { $1 }
                    changed.append(tables[table]![index])
                }
                return changed
            }

            private func new(_ table: String, _ body: Row, _ user: String) throws -> Row {
                let needed = ["houses": 3, "rooms": 2, "comments": 1][table] ?? 0
                guard level(of: body, user) >= needed else { throw Refusal.rights }
                var row = body
                row["id"] = body["id"] ?? UUID().uuidString.lowercased()
                guard !(tables[table] ?? []).contains(where: { $0["id"] as? String == row["id"] as? String }) else {
                    throw Refusal(status: 409, message: "Duplicate key.")
                }
                row["responsible_id"] = user
                row["created_at"] = ISO8601DateFormatter().string(from: Date())
                if table == "rooms" { row["changes_count"] = 0 }
                if table == "comments" { row["author_id"] = user }
                return row
            }

            /// The names PostgREST embeds from `profiles`.
            private func embedded(_ row: Row) -> Row {
                func name(_ id: Any?) -> Any {
                    let profile = tables["profiles"]?.first { $0["user_id"] as? String == id as? String }
                    return ["display_name": profile?["display_name"] ?? "?"]
                }
                return row.merging(["author": name(row["author_id"]), "user": name(row["user_id"])]) { $1 }
            }

            // MARK: Functions

            private func rpc(_ name: String, _ body: Row, _ user: String) throws -> Any {
                switch name {
                case "scope_level": return level(body["p"], body["h"], body["r"], user)
                case "is_admin": return false
                case "grant_access":
                    guard level(body["p"], body["h"], body["r"], user) >= 3 else { throw Refusal.rights }
                    guard let target = account(body["target_email"] as? String ?? "") else {
                        throw Refusal(status: 400, message: "No active account with this email")
                    }
                    let grant = grant(user: target, role: body["new_role"] as? String ?? "", body)
                    tables["access_grants"]?.removeAll { old in
                        ["user_id", "project_id", "house_id", "room_id"].allSatisfy {
                            old[$0] as? String == grant[$0] as? String
                        }
                    }
                    tables["access_grants"]?.append(grant)
                case "revoke_access":
                    tables["access_grants"]?.removeAll { $0["id"] as? String == body["grant_id"] as? String }
                default: throw Refusal(status: 404, message: "No function \(name)")
                }
                return NSNull()
            }
            private func grant(user: String, role: String, _ scope: Row) -> Row {
                [
                    "id": UUID().uuidString.lowercased(), "user_id": user, "role": role,
                    "project_id": scope["p"] ?? NSNull(), "house_id": scope["h"] ?? NSNull(),
                    "room_id": scope["r"] ?? NSNull(),
                ]
            }

            // MARK: Rights

            private func level(_ p: Any?, _ h: Any?, _ r: Any?, _ user: String) -> Int {
                func text(_ value: Any?) -> String? { value as? String }
                for (table, id) in [("projects", p), ("houses", h), ("rooms", r)] {
                    let row = (tables[table] ?? []).first { text(id) != nil && text($0["id"]) == text(id) }
                    if let row, text(row["responsible_id"]) == user { return 3 }
                }
                return (tables["access_grants"] ?? []).filter { grant in
                    text(grant["user_id"]) == user && text(grant["project_id"]) == text(p)
                        && (text(grant["house_id"]) == nil || text(grant["house_id"]) == text(h))
                        && (text(grant["room_id"]) == nil || text(grant["room_id"]) == text(r))
                }.map { text($0["role"]) == "member" ? 2 : 1 }.max() ?? 0
            }
            /// The level on the place a new house, room or comment goes into.
            private func level(of row: Row, _ user: String) -> Int {
                level(row["project_id"], row["house_id"], row["room_id"], user)
            }
            private func ownLevel(_ table: String, _ row: Row, _ user: String) -> Int {
                switch table {
                case "projects": return level(row["id"], nil, nil, user)
                case "houses": return level(row["project_id"], row["id"], nil, user)
                case "rooms": return level(row["project_id"], row["house_id"], row["id"], user)
                default: return level(of: row, user)
                }
            }
            private func canSee(_ table: String, _ row: Row, _ user: String) -> Bool {
                if table == "profiles" || ownLevel(table, row, user) >= (table == "access_grants" ? 3 : 1) {
                    return true
                }
                // A house or project also shows on the way to something shared inside it.
                let key = ["projects": "project_id", "houses": "house_id"][table]
                return (tables["access_grants"] ?? []).contains { grant in
                    grant["user_id"] as? String == user && key != nil
                        && grant[key!] as? String == row["id"] as? String
                }
            }
            private func canChange(_ table: String, _ row: Row, _ user: String) -> Bool {
                ownLevel(table, row, user) >= (table == "rooms" ? 2 : 3)
            }
            private func canDelete(_ table: String, _ row: Row, _ user: String) -> Bool {
                (table == "comments" && row["author_id"] as? String == user) || ownLevel(table, row, user) >= 3
            }

            // MARK: Files

            private func storage(_ method: String, _ path: [String], _ body: Data, overwrite: String?) throws -> (
                Int, Data
            ) {
                let name = path.drop { $0 != SupabaseClient.bucket }.dropFirst().joined(separator: "/")
                switch method {
                case "POST":
                    guard files[name] == nil || overwrite == "true" else {
                        throw Refusal(status: 409, message: "The resource already exists")
                    }
                    files[name] = body
                case "DELETE": files[name] = nil
                default:
                    guard let file = files[name] else { throw Refusal(status: 404, message: "Object not found") }
                    return (200, file)
                }
                return (200, Data("{}".utf8))
            }
        }
    }

    extension URLRequest {
        /// The body; a `URLProtocol` gets it as a stream instead of `httpBody`.
        fileprivate func bodyData() -> Data {
            if let httpBody { return httpBody }
            guard let stream = httpBodyStream else { return Data() }
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                data.append(buffer, count: count)
            }
            return data
        }
    }
#endif
