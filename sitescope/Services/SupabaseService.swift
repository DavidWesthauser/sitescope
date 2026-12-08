import Foundation

/// The server side of sync (T-008). Rooms are written with their `changes_count` counter: an update names the value it
/// is based on and sets the next one, so an empty answer means someone else changed or deleted the room meanwhile.
/// Room content and files go to the storage-bucket.
@MainActor protocol RemoteSyncing: AnyObject {
    /// Every row of a table the user may see (RLS filters them).
    func fetchAll(_ entity: SyncEntity) async throws -> [JSONObject]
    func fetchRoom(_ id: UUID) async throws -> JSONObject?
    /// Creates the room with the phone's id. Throws `HTTPFailure` 409 when it already exists.
    func insertRoom(_ fields: JSONObject) async throws -> JSONObject
    /// The updated row, or nil when `changes_count` is no longer `revision` (or the room was deleted).
    func updateRoom(_ id: UUID, revision: Int, _ fields: JSONObject) async throws -> JSONObject?
    func upload(path: String, data: Data, type: String, overwrite: Bool) async throws
    /// The file, or nil when there is none at that path.
    func download(path: String) async throws -> Data?
}

/// Everything the view model (`AppViewModel`) asks the server: sync, files, comments, rights and the online-only changes.
/// Tests can pass a fake.
@MainActor protocol RemoteService: RemoteSyncing, AccessManaging, CommentBackend {
    func insert(_ entity: SyncEntity, _ fields: JSONObject) async throws -> JSONObject
    func rename(_ key: RecordKey, to name: String) async throws
    func describe(_ key: RecordKey, as text: String?) async throws
    func delete(_ key: RecordKey) async throws
    /// Every grant inside a project, on the project, its houses and rooms.
    func projectGrants(_ project: UUID) async throws -> [AccessGrant]
    func comments(on scope: AccessScope) async throws -> [Comment]
    func commentCount(on scope: AccessScope) async throws -> Int
    func setCommentHidden(_ id: UUID, hidden: Bool) async throws
}

/// Supabase: sync, the online-only changes of projects, houses and rooms, and rights. Knows table, RPC and bucket
/// names; every right is enforced by RLS.
@MainActor final class SupabaseService: RemoteService {
    private let backend: SupabaseClient
    init(backend: SupabaseClient) { self.backend = backend }

    private func rows(_ data: Data) throws -> [JSONObject] { try JSONDecoder().decode([JSONObject].self, from: data) }
    private func body(_ value: some Encodable) throws -> Data { try JSONEncoder().encode(value) }
    private func id(_ value: UUID) -> String { "id=eq.\(value.uuidString.lowercased())" }

    // MARK: Sync

    func fetchAll(_ entity: SyncEntity) async throws -> [JSONObject] {
        try rows(await backend.send("GET", "/rest/v1/\(entity.table)?select=*"))
    }
    func fetchRoom(_ room: UUID) async throws -> JSONObject? {
        try rows(await backend.send("GET", "/rest/v1/rooms?select=*&\(id(room))")).first
    }
    func insertRoom(_ fields: JSONObject) async throws -> JSONObject {
        let result = try rows(
            await backend.send("POST", "/rest/v1/rooms", body: body(fields), prefer: "return=representation"))
        guard let row = result.first else { throw AppError.message("The server did not return the new room.") }
        return row
    }
    func updateRoom(_ room: UUID, revision: Int, _ fields: JSONObject) async throws -> JSONObject? {
        var fields = fields
        fields[RoomColumns.changesCount] = .number(Double(revision + 1))
        let counter = RoomColumns.changesCount
        // The column is nullable; a room that never counted (null) is at 0.
        let match =
            revision == 0 ? "or=(\(counter).eq.0,\(counter).is.null)" : "\(counter)=eq.\(revision)"
        return try rows(
            await backend.send(
                "PATCH", "/rest/v1/rooms?\(id(room))&\(match)", body: body(fields), prefer: "return=representation")
        ).first
    }
    /// Room files are never overwritten, so one that already exists from an interrupted upload counts as done.
    func upload(path: String, data: Data, type: String, overwrite: Bool = false) async throws {
        do {
            try await backend.upload(path: path, data: data, type: type, overwrite: overwrite)
        } catch let failure as HTTPFailure
            where !overwrite
            && (failure.status == 409 || failure.message.localizedCaseInsensitiveContains("already exists"))
        {
            return
        }
    }
    /// Removes a file; one that is already gone counts as removed.
    func deleteFile(path: String) async throws {
        do {
            try await backend.deleteFile(path: path)
        } catch let failure as HTTPFailure where failure.status == 404 {
            return
        }
    }
    func download(path: String) async throws -> Data? {
        do {
            return try await backend.download(path: path)
        } catch let failure as HTTPFailure
            where [400, 404].contains(failure.status) || failure.message.localizedCaseInsensitiveContains("not found")
        {
            return nil
        }
    }

    // MARK: Online-only changes (projects and houses have no changes_count)

    func insert(_ entity: SyncEntity, _ fields: JSONObject) async throws -> JSONObject {
        let result = try rows(
            await backend.send("POST", "/rest/v1/\(entity.table)", body: body(fields), prefer: "return=representation"))
        guard let row = result.first else { throw AppError.message("The server did not return the new record.") }
        return row
    }
    func rename(_ key: RecordKey, to name: String) async throws {
        try await backend.update(key.entity.table, id: key.id, value: ["name": name])
    }
    /// Sets a project's or house's description; nil clears it.
    func describe(_ key: RecordKey, as text: String?) async throws {
        try await backend.update(key.entity.table, id: key.id, value: ["description": text])
    }
    func delete(_ key: RecordKey) async throws {
        try await backend.delete(key.entity.table, id: key.id)
    }
    /// Every grant in a project the caller may see (own ones, and all of a scope they are responsible for).
    func projectGrants(_ project: UUID) async throws -> [AccessGrant] {
        try await backend.list(
            "access_grants", select: "*,user:profiles!access_grants_user_id_fkey(display_name)",
            query: "&project_id=eq.\(project.uuidString.lowercased())")
    }

    // MARK: Comments (online only)

    /// The comments made exactly at `scope` (not those of houses or rooms inside it), with the author's name.
    /// `comments` has two foreign keys to `profiles`, so the embed names the constraint.
    func comments(on scope: AccessScope) async throws -> [Comment] {
        let house = scope.houseID.map { "eq.\($0)" } ?? "is.null"
        let room = scope.roomID.map { "eq.\($0)" } ?? "is.null"
        return try await backend.list(
            "comments", select: "*,author:profiles!comments_author_id_fkey(display_name)",
            query: "&project_id=eq.\(scope.project.id)&house_id=\(house)&room_id=\(room)&order=created_at")
    }
    /// How many comments the caller can read at exactly `scope`.
    func commentCount(on scope: AccessScope) async throws -> Int {
        struct Row: Decodable { let id: UUID }
        let house = scope.houseID.map { "eq.\($0)" } ?? "is.null"
        let room = scope.roomID.map { "eq.\($0)" } ?? "is.null"
        let rows: [Row] = try await backend.list(
            "comments", select: "id", query: "&project_id=eq.\(scope.project.id)&house_id=\(house)&room_id=\(room)")
        return rows.count
    }
    /// The database sets the author and the time. Attachments are uploaded before, under `id`.
    func addComment(
        id: UUID, body: String?, imagePath: String?, audioPath: String?, on scope: AccessScope,
        replyingTo parent: UUID?
    ) async throws {
        let fields: [String: String?] = [
            "id": id.uuidString.lowercased(), "project_id": scope.project.id.uuidString,
            "house_id": scope.houseID?.uuidString, "room_id": scope.roomID?.uuidString,
            "parent_id": parent?.uuidString, "body": body, "image_path": imagePath, "audio_path": audioPath,
        ]
        _ = try await backend.send(
            "POST", "/rest/v1/comments", body: JSONEncoder().encode(fields), prefer: "return=minimal")
    }
    func deleteComment(_ id: UUID) async throws {
        try await backend.delete("comments", id: id)
    }
    /// Admins only (`set_comment_hidden`).
    func setCommentHidden(_ id: UUID, hidden: Bool) async throws {
        struct Arguments: Encodable {
            let comment: UUID
            let hidden: Bool
        }
        try await backend.rpc("set_comment_hidden", body: Arguments(comment: id, hidden: hidden))
    }

    // MARK: Rights

    func level(on scope: AccessScope) async throws -> AccessLevel {
        let value = try await backend.rpc("scope_level", body: ScopeArguments(scope: scope), returning: Int.self)
        return AccessLevel(serverValue: value)
    }
    func isAdmin() async throws -> Bool {
        try await backend.rpc("is_admin", body: [String: String](), returning: Bool.self)
    }

    /// `access_grants` has two foreign keys to `profiles`, so the embed names the constraint.
    func grants(on scope: AccessScope) async throws -> [AccessGrant] {
        let house = scope.houseID.map { "eq.\($0)" } ?? "is.null"
        let room = scope.roomID.map { "eq.\($0)" } ?? "is.null"
        return try await backend.list(
            "access_grants", select: "*,user:profiles!access_grants_user_id_fkey(display_name)",
            query: "&project_id=eq.\(scope.project.id)&house_id=\(house)&room_id=\(room)&order=created_at")
    }
    func grant(_ role: AccessRole, on scope: AccessScope, toEmail email: String) async throws {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { throw AppError.message("Enter the person's email.") }
        try await backend.rpc("grant_access", body: GrantArguments(email: address, role: role, scope: scope))
    }
    func revoke(_ grant: AccessGrant) async throws {
        try await backend.rpc("revoke_access", arguments: ["grant_id": grant.id.uuidString])
    }
    func setResponsible(_ person: UUID, of scope: AccessScope) async throws {
        let update = ResponsibleUpdate(responsible_id: person)
        switch scope {
        case .project(let project): try await backend.update("projects", id: project.id, value: update)
        case .house(_, let house): try await backend.update("houses", id: house.id, value: update)
        case .room(_, _, let room): try await backend.update("rooms", id: room.id, value: update)
        }
    }

    // MARK: People

    func profiles() async throws -> [Profile] {
        try await backend.list("profiles", query: "&order=display_name")
    }
    func setDisplayName(_ name: String, of profile: Profile) async throws {
        try await backend.update("profiles", key: "user_id", id: profile.user_id, value: ["display_name": name])
    }
    func setActive(_ active: Bool, of profile: Profile) async throws {
        try await backend.update("profiles", key: "user_id", id: profile.user_id, value: ["is_active": active])
    }
}
