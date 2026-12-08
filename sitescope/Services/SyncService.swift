import Foundation

/// Uploads rooms changed on the phone and reads the server's state into local storage (T-008).
///
/// A room is written in three steps: its files (scan, photos, image), its content file `room-<n+1>.json` in the
/// storage-bucket, then its row with `changes_count` raised from `n` to `n+1`. If `changes_count` is no longer `n`, someone
/// else saved in between: the engine reads their row and content, merges, and tries again. Projects and houses have
/// no changes_count; they change online only and are just read here.
///
/// Never throws to the caller and never blocks a screen: being offline leaves the queue for the next pass; a change
/// the server refuses is marked failed with its reason, so the user can retry it.
@MainActor final class SyncService {
    private let storage: LocalDataStore
    private let remote: RemoteSyncing
    private let policy: ConflictPolicy
    private(set) var isSyncing = false
    private(set) var isOffline = false
    /// Why the last pass could not read part of the server.
    private(set) var problem: String?
    var onStateChange: (@MainActor () -> Void)?
    private var anotherPass = false
    /// Rooms recreated after another device deleted them. Their `changes_count` start again, so their first content file
    /// may replace an old one with the same name; nobody else writes to a room that was just recreated.
    private var recreated = Set<UUID>()

    init(storage: LocalDataStore, remote: RemoteSyncing, policy: ConflictPolicy = LastChangeWins()) {
        self.storage = storage
        self.remote = remote
        self.policy = policy
    }

    /// One sync, or a follow-up once the running one ends if changes arrive meanwhile.
    func sync() async {
        if isSyncing {
            anotherPass = true
            return
        }
        isSyncing = true
        onStateChange?()
        defer {
            isSyncing = false
            onStateChange?()
        }
        repeat {
            anotherPass = false
            await pass()
        } while anotherPass && !isOffline
    }

    /// Clears the failure of one room (or all) so the next pass tries it again.
    func retry(_ room: UUID? = nil) async {
        try? await storage.change { data in
            for i in data.outbox.indices where room == nil || data.outbox[i].key.id == room {
                data.outbox[i].lastError = nil
            }
        }
        await sync()
    }

    private func pass() async {
        do {
            try await push()
            try await pull()
            isOffline = false
            try? await storage.change { $0.lastSync = Date() }
        } catch {
            if Self.isOffline(error) { isOffline = true } else { problem = error.localizedDescription }
        }
        onStateChange?()
    }

    static func isOffline(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        let offline: [URLError.Code] = [
            .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
            .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed,
        ]
        return offline.contains(error.code)
    }

    /// The server's own words for refusals, but not its internals: a missing column, table or bucket means the
    /// database is not on the version the app expects yet.
    static func readable(_ error: Error) -> String {
        let text = error.localizedDescription
        let schema = ["schema cache", "does not exist", "column", "relation", "bucket"]
        guard schema.contains(where: { text.localizedCaseInsensitiveContains($0) }) else { return text }
        return "Can’t be stored online yet."
    }

    // MARK: Upload

    /// Each waiting room once per sync, in the order they were changed. A room created while resolving a conflict
    /// (a scan kept as a new room) goes up in the same sync.
    private func push() async throws {
        var attempted = Set<UUID>()
        while let item = storage.data.outbox.first(where: { $0.lastError == nil && !attempted.contains($0.key.id) }) {
            attempted.insert(item.key.id)
            do {
                try await pushRoom(item.key.id)
            } catch {
                // Offline or signed out: stop and keep everything queued. Anything else: mark this room failed.
                if Self.isOffline(error) || (error as? HTTPFailure)?.status == 401 { throw error }
                let reason = Self.readable(error)
                try await storage.change { data in
                    guard let i = data.outbox.firstIndex(where: { $0.key == item.key }) else { return }
                    data.outbox[i].failures += 1
                    data.outbox[i].lastError = reason
                }
            }
        }
    }

    private func finish(_ room: UUID) async throws {
        try await storage.change { $0.outbox.removeAll { $0.key.id == room } }
    }
    private func revision(of row: JSONObject) -> Int { row[RoomColumns.changesCount]?.integer ?? 0 }
    private func fields(_ object: JSONObject, _ names: [String]) -> JSONObject {
        object.filter { names.contains($0.key) }
    }

    private func pushRoom(_ id: UUID) async throws {
        // Inserting, then up to three merges; even a busy room settles in that many rounds.
        for _ in 0..<4 {
            guard let room = storage.data.rooms.first(where: { $0.id == id }) else { return try await finish(id) }
            let local = try RecordCoding.object(room)
            let content = RoomScan(room: room, drawings: storage.data.drawings)
            guard let base = storage.data.base(of: id) else {
                try await insert(room, local)
                continue
            }
            try await upload(storage.data.pendingAssets(of: room, content: content))
            let rowChanges = RoomColumns.editable.reduce(into: JSONObject()) { changes, field in
                if local[field] ?? .null != base.row[field] ?? .null { changes[field] = local[field] ?? .null }
            }
            let scanChanged = content != (base.content ?? RoomScan(coordinate_id: room.coordinate_id))
            if rowChanges.isEmpty && !scanChanged { return try await finish(id) }
            if scanChanged {
                try await remote.upload(
                    path: StoragePaths.scanData(room, revision: base.revision + 1),
                    data: JSONEncoder().encode(content), type: "application/json", overwrite: recreated.contains(id))
            }
            if let row = try await remote.updateRoom(id, revision: base.revision, rowChanges) {
                let saved = RoomBase(
                    revision: revision(of: row), row: row, content: scanChanged ? content : base.content)
                try await storage.change { $0.setBase(saved, of: id) }
                recreated.remove(id)
                return try await finish(id)
            }
            try await resolve(room, local: local, content: content, base: base)
        }
    }

    /// Creates the room on the server; if it already exists (an earlier upload got through before the app
    /// stopped), adopts it. Its content follows in the next round, as an update.
    private func insert(_ room: Room, _ local: JSONObject) async throws {
        let row: JSONObject
        do {
            row = try await remote.insertRoom(fields(local, RoomColumns.insert))
        } catch let failure as HTTPFailure where failure.status == 409 {
            guard let existing = try await remote.fetchRoom(room.id) else { throw failure }
            row = existing
        }
        let base = RoomBase(revision: revision(of: row), row: row, content: nil)
        try await storage.change { $0.setBase(base, of: room.id) }
    }

    /// Someone else saved the room since the phone's base. Reads their version, merges, and leaves the merged room
    /// on the phone for the next round.
    private func resolve(_ room: Room, local: JSONObject, content: RoomScan, base: RoomBase) async throws {
        guard let row = try await remote.fetchRoom(room.id) else {
            // Deleted on another device while edited here: the edit wins and the room comes back.
            recreated.insert(room.id)
            try await storage.change { $0.setBase(nil, of: room.id) }
            try await notify("“\(room.name)” was deleted on another device. Your changes kept it.")
            return
        }
        let theirs = try await downloadContent(of: room, revision: revision(of: row))
        let rowMerge = FieldMerge.merge(RoomColumns.editable, base: base.row, local: local, remote: row, policy: policy)
        let scanMerge = ScanMerge.merge(
            base: base.content, local: content, remote: theirs ?? RoomScan(coordinate_id: room.coordinate_id),
            policy: policy)
        if scanMerge.keepScanAsNewRoom {
            return try await keepScanAsNewRoom(room, content: content, row: row, theirs: theirs)
        }
        let newBase = RoomBase(revision: revision(of: row), row: row, content: theirs)
        var merged = try RecordCoding.decode(Room.self, from: rowMerge.merged)
        scanMerge.scan.apply(to: &merged)
        let mergedRoom = merged
        try await storage.change { data in
            if let i = data.rooms.firstIndex(where: { $0.id == room.id }) { data.rooms[i] = mergedRoom }
            data.drawings.removeAll { $0.room_id == room.id }
            data.drawings += scanMerge.scan.drawings
            data.setBase(newBase, of: room.id)
        }
        let texts = rowMerge.conflicts.map { "Both changed the \($0) of “\(room.name)”; your version was kept." }
        for text in texts + scanMerge.resolved { try await notify(text) }
    }

    /// The server already has another scan of this room. The server's room stays as it is; the phone's scan, its
    /// image and its drawings move to a new room next to it, so neither scan is lost.
    private func keepScanAsNewRoom(_ room: Room, content: RoomScan, row: JSONObject, theirs: RoomScan?)
        async throws
    {
        var copy = room
        copy.id = UUID()
        copy.name = String("\(room.name) (new scan)".prefix(DisplayName.maximumLength))
        copy.responsible_id = nil
        // Files live under their room's folder, so the copy gets its own copies.
        var moved: [String: String] = [:]
        let paths =
            [room.map_path, StoragePaths.roomImage(room)].compactMap { $0 } + content.drawings.compactMap(\.image?.path)
        for path in paths {
            let newPath = path.replacingOccurrences(
                of: room.id.uuidString.lowercased(), with: copy.id.uuidString.lowercased())
            if storage.hasAsset(path) { try storage.writeAsset(path: newPath, data: storage.readAsset(path: path)) }
            moved[path] = newPath
        }
        copy.map_path = room.map_path.flatMap { moved[$0] }
        let newRoom = copy
        let drawings = content.drawings.map { drawing -> Annotation in
            var moving = drawing
            moving.room_id = newRoom.id
            if let path = moving.image?.path { moving.image?.path = moved[path] ?? path }
            return moving
        }
        var original = try RecordCoding.decode(Room.self, from: row)
        (theirs ?? RoomScan(coordinate_id: room.coordinate_id)).apply(to: &original)
        let serverRoom = original
        let base = RoomBase(revision: revision(of: row), row: row, content: theirs)
        let text = "“\(room.name)” was scanned on another device too. Your scan is kept as “\(newRoom.name)”."
        try await storage.change { data in
            if let i = data.rooms.firstIndex(where: { $0.id == room.id }) { data.rooms[i] = serverRoom }
            data.drawings.removeAll { $0.room_id == room.id }
            data.drawings += theirs?.drawings ?? []
            data.setBase(base, of: room.id)
            data.outbox.removeAll { $0.key.id == room.id }
            data.rooms.append(newRoom)
            data.drawings += drawings
            data.pendingAssets += moved.values
            Outbox.enqueue(room: newRoom.id, into: &data.outbox)
            data.notices.append(SyncNotice(text: text))
        }
    }

    private func upload(_ paths: [String]) async throws {
        for path in paths {
            if storage.hasAsset(path) {
                let type =
                    path.hasSuffix(".png")
                    ? "image/png" : path.hasSuffix(".jpg") ? "image/jpeg" : "application/octet-stream"
                // Images keep one name, so a new one replaces the old; scans and photos never change.
                try await remote.upload(
                    path: path, data: try storage.readAsset(path: path), type: type,
                    overwrite: StoragePaths.isImage(path))
            }
            try await storage.change { $0.pendingAssets.removeAll { $0 == path } }
        }
    }

    /// The content of `revision`, or of the newest earlier revision that has one: a rename or a change of only the
    /// row raises `changes_count` without writing a new content file.
    private func downloadContent(of room: Room, revision: Int) async throws -> RoomScan? {
        var current = revision
        while current > 0 && current > revision - 20 {
            if let data = try await remote.download(path: StoragePaths.scanData(room, revision: current)) {
                return try JSONDecoder().decode(RoomScan.self, from: data)
            }
            current -= 1
        }
        return nil
    }

    private func notify(_ text: String) async throws {
        try await storage.change { $0.notices.append(SyncNotice(text: text)) }
    }

    // MARK: Download

    /// Takes over every visible project and house, and every room that does not wait for upload; reads a room's
    /// content only when its `changes_count` changed. Records gone from the server are removed, except rooms with
    /// waiting changes (an edit beats a delete).
    private func pull() async throws {
        var unreadable: [String] = []
        var rows: [SyncEntity: [JSONObject]] = [:]
        for entity in SyncEntity.allCases {
            do {
                rows[entity] = try await remote.fetchAll(entity)
            } catch let failure as HTTPFailure where failure.status != 401 {
                unreadable.append(entity.table)
            }
        }
        let projects = (rows[.project] ?? []).compactMap { try? RecordCoding.decode(Project.self, from: $0) }
        let houses = (rows[.house] ?? []).compactMap { try? RecordCoding.decode(House.self, from: $0) }
        let readProjects = rows[.project] != nil
        let readHouses = rows[.house] != nil
        try await storage.change { data in
            if readProjects { data.projects = projects }
            if readHouses { data.houses = houses }
        }
        guard let roomRows = rows[.room] else { return report(unreadable) }
        var seen = Set<UUID>()
        for row in roomRows {
            guard var room = try? RecordCoding.decode(Room.self, from: row) else { continue }
            seen.insert(room.id)
            guard !storage.data.isWaiting(room.id) else { continue }
            let revision = revision(of: row)
            let known = storage.data.base(of: room.id)
            var content = known?.content
            if known == nil || known?.revision != revision {
                do {
                    content = try await downloadContent(of: room, revision: revision)
                } catch let failure as HTTPFailure where failure.status != 401 {
                    unreadable.append("room files")
                }
            }
            content?.apply(to: &room)
            let taken = room
            let downloaded = content
            let base = RoomBase(revision: revision, row: row, content: content)
            try await storage.change { data in
                if let i = data.rooms.firstIndex(where: { $0.id == taken.id }) {
                    data.rooms[i] = taken
                } else {
                    data.rooms.append(taken)
                }
                if let downloaded {
                    data.drawings.removeAll { $0.room_id == taken.id }
                    data.drawings += downloaded.drawings
                }
                data.setBase(base, of: taken.id)
            }
        }
        let knownHouses = readHouses ? Set(houses.map(\.id)) : nil
        try await storage.change { data in
            for room in data.rooms where !seen.contains(room.id) {
                if !data.isWaiting(room.id) {
                    data.forgetRoom(room.id)
                } else if let knownHouses, !knownHouses.contains(room.house_id) {
                    // Its house or project was deleted (or is no longer shared), so the room cannot come back.
                    data.forgetRoom(room.id)
                    data.notices.append(
                        SyncNotice(
                            text: "“\(room.name)” was removed with its house or project on another device; "
                                + "your changes to it couldn’t be kept."))
                }
            }
        }
        report(unreadable)
    }

    private func report(_ unreadable: [String]) {
        problem =
            unreadable.isEmpty
            ? nil
            : "Some data (\(unreadable.joined(separator: ", "))) can’t be read online yet; this iPhone’s copy is shown."
    }
}

extension LocalData {
    /// Files a room refers to that are not in the storage-bucket yet.
    func pendingAssets(of room: Room, content: RoomScan) -> [String] {
        let paths = [room.map_path, StoragePaths.roomImage(room)] + content.drawings.map { $0.image?.path }
        return paths.compactMap { $0 }.filter(pendingAssets.contains)
    }
}
