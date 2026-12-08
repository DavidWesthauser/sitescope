import Foundation

/// Local-first room work (T-008): every change is written to the phone, the room is queued, and `changed` asks the
/// sync engine to upload it. Works the same with and without network. Projects and houses are only cached here;
/// they change online (`AppViewModel`), and these helpers mirror the result.
@MainActor final class LocalRepository: DataRepository {
    let storage: LocalDataStore
    /// Called after every change, so sync can start.
    var changed: (@MainActor () -> Void)?
    /// Reads a file from the storage-bucket when the phone does not have it.
    var fetchAsset: (@MainActor (String) async throws -> Data?)?

    init(storage: LocalDataStore) { self.storage = storage }

    private func save(_ operation: @escaping @MainActor (inout LocalData) throws -> Void) async throws {
        try await storage.change(operation)
        changed?()
    }
    private func updateRoom(_ id: UUID, _ edit: @escaping (inout Room) -> Void) async throws {
        try await save { data in
            guard let i = data.rooms.firstIndex(where: { $0.id == id }) else {
                throw AppError.message("This room no longer exists.")
            }
            edit(&data.rooms[i])
            Outbox.enqueue(room: id, into: &data.outbox)
        }
    }

    // MARK: Rooms

    func createRoom(_ room: Room) async throws {
        try room.validate()
        try await save { data in
            data.rooms.append(room)
            Outbox.enqueue(room: room.id, into: &data.outbox)
        }
    }
    func updateRoomDetails(_ room: Room) async throws {
        try await updateRoom(room.id) { saved in
            saved.height = room.height
            saved.length = room.length
            saved.width = room.width
            saved.status = room.status
            // The database computes the area; until it answers, the phone shows the same product.
            saved.area = room.length.flatMap { length in room.width.map { length * $0 } }
        }
    }
    func describeRoom(_ room: Room, as text: String?) async throws {
        try await updateRoom(room.id) { $0.description = text }
    }
    /// The image is a file only: saved on the phone, then uploaded under the room's fixed image name.
    func setRoomImage(_ room: Room, data: Data) async throws {
        let path = StoragePaths.roomImage(room)
        try storage.writeAsset(path: path, data: data)
        try await save { data in
            if !data.pendingAssets.contains(path) { data.pendingAssets.append(path) }
            Outbox.enqueue(room: room.id, into: &data.outbox)
        }
    }
    /// A published scan and its coordinate system never change: drawings are placed in them. A new scan of a
    /// scanned room is a new room.
    func publishRoom(_ room: Room) async throws {
        try room.validate()
        try await save { data in
            guard let i = data.rooms.firstIndex(where: { $0.id == room.id }),
                data.rooms[i].coordinate_id == room.coordinate_id
            else { throw AppError.message("The room's coordinate system changed. Open the room again.") }
            let old = data.rooms[i]
            if old.map_path != nil
                && (old.map_path != room.map_path || old.scan_guide_jpeg != room.scan_guide_jpeg
                    || old.surfaces != room.surfaces)
            {
                throw AppError.message("A saved scan cannot be replaced. Create a new room to scan again.")
            }
            data.rooms[i] = room
            Outbox.enqueue(room: room.id, into: &data.outbox)
        }
    }

    // MARK: Drawings

    func loadAnnotations(of room: Room) async throws -> [Annotation] {
        storage.data.drawings.filter { $0.room_id == room.id }
    }
    func saveDrawing(_ item: Annotation, in room: Room) async throws {
        try RecordRules.checkDrawing(item, in: room)
        try await save { data in
            guard
                data.rooms.contains(where: {
                    $0.id == room.id && $0.coordinate_id == room.coordinate_id && $0.map_path != nil
                })
            else { throw AppError.message("The room's scan is not available.") }
            if let i = data.drawings.firstIndex(where: { $0.id == item.id }) {
                data.drawings[i] = item
            } else {
                data.drawings.append(item)
            }
            Outbox.enqueue(room: room.id, into: &data.outbox)
        }
    }
    func deleteDrawing(_ item: Annotation) async throws {
        try await save { data in
            data.drawings.removeAll { $0.id == item.id }
            Outbox.enqueue(room: item.room_id, into: &data.outbox)
        }
    }

    // MARK: Files

    func downloadAsset(path: String) async throws -> Data {
        if storage.hasAsset(path) { return try storage.readAsset(path: path) }
        guard let fetchAsset, let data = try await fetchAsset(path) else {
            throw AppError.message("This file is not on this iPhone yet.")
        }
        try storage.writeAsset(path: path, data: data)
        return data
    }
    func uploadAsset(path: String, data: Data, type: String) async throws {
        try storage.writeAsset(path: path, data: data)
        try await storage.change { if !$0.pendingAssets.contains(path) { $0.pendingAssets.append(path) } }
    }

    // MARK: Sync notices

    /// Removes one notice about what sync did, or all of them when `id` is nil.
    func dismissNotices(_ id: UUID?) async throws {
        try await storage.change { data in
            if let id { data.notices.removeAll { $0.id == id } } else { data.notices.removeAll() }
        }
    }

    // MARK: Mirroring online changes

    func cache(_ project: Project) async throws {
        try await storage.change { data in
            data.projects.removeAll { $0.id == project.id }
            data.projects.append(project)
        }
    }
    func cache(_ house: House) async throws {
        try await storage.change { data in
            data.houses.removeAll { $0.id == house.id }
            data.houses.append(house)
        }
    }
    /// After a room was renamed online: its new row is the new base; the phone's other changes stay queued.
    func cacheRenamed(_ room: UUID, row: JSONObject) async throws {
        try await storage.change { data in
            guard let i = data.rooms.firstIndex(where: { $0.id == room }) else { return }
            if case .string(let name)? = row["name"] { data.rooms[i].name = name }
            let base = RoomBase(
                revision: row[RoomColumns.changesCount]?.integer ?? 0, row: row, content: data.base(of: room)?.content)
            data.setBase(base, of: room)
        }
    }
    /// After something was deleted online: it and everything inside it leave the phone.
    func forget(_ key: RecordKey) async throws {
        try await storage.change { data in
            switch key.entity {
            case .project:
                for room in data.rooms where room.project_id == key.id { data.forgetRoom(room.id) }
                data.houses.removeAll { $0.project_id == key.id }
                data.projects.removeAll { $0.id == key.id }
            case .house:
                for room in data.rooms where room.house_id == key.id { data.forgetRoom(room.id) }
                data.houses.removeAll { $0.id == key.id }
            case .room:
                data.forgetRoom(key.id)
            }
        }
    }
}
