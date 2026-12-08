import Foundation

/// Projects, houses, rooms and drawings: input is validated here, the services store it.
extension AppViewModel {
    /// The new record belongs to its creator, who is responsible for it, until the next sync says otherwise.
    private func own(_ scope: AccessScope) async throws {
        try await storage?.change { $0.levels[scope.cacheKey] = AccessLevel.responsible.rawValue }
    }
    /// The description to store, or an error when it is too long.
    private static func description(_ value: String) throws -> String? {
        guard let text = DescriptionText.normalized(value) else {
            throw AppError.message("Use at most \(DescriptionText.maximumLength) characters.")
        }
        return text
    }

    // MARK: Projects and houses (online only)

    func createProject(name value: String) async throws {
        let remote = try requireOnline()
        let name = try DisplayName.validated(value)
        let row = try await remote.insert(
            .project, ["id": .string(UUID().uuidString.lowercased()), "name": .string(name)])
        let project = try RecordCoding.decode(Project.self, from: row)
        try await requireLocal().cache(project)
        try await own(.project(project))
    }
    func renameProject(_ project: Project, name value: String) async throws {
        let name = try DisplayName.validated(value)
        try await requireOnline().rename(RecordKey(.project, project.id), to: name)
        var renamed = project
        renamed.name = name
        try await requireLocal().cache(renamed)
    }
    func describeProject(_ project: Project, as value: String) async throws {
        let text = try Self.description(value)
        try await requireOnline().describe(RecordKey(.project, project.id), as: text)
        var described = project
        described.description = text
        try await requireLocal().cache(described)
    }
    func deleteProject(_ project: Project) async throws {
        try await requireOnline().delete(RecordKey(.project, project.id))
        try await requireLocal().forget(RecordKey(.project, project.id))
    }

    func createHouse(in project: Project, name value: String) async throws {
        let remote = try requireOnline()
        let name = try DisplayName.validated(value)
        let row = try await remote.insert(
            .house,
            [
                "id": .string(UUID().uuidString.lowercased()),
                "project_id": .string(project.id.uuidString.lowercased()),
                "name": .string(name),
            ])
        let house = try RecordCoding.decode(House.self, from: row)
        try await requireLocal().cache(house)
        try await own(.house(project, house))
    }
    func renameHouse(_ house: House, name value: String) async throws {
        let name = try DisplayName.validated(value)
        try await requireOnline().rename(RecordKey(.house, house.id), to: name)
        var renamed = house
        renamed.name = name
        try await requireLocal().cache(renamed)
    }
    func describeHouse(_ house: House, as value: String) async throws {
        let text = try Self.description(value)
        try await requireOnline().describe(RecordKey(.house, house.id), as: text)
        var described = house
        described.description = text
        try await requireLocal().cache(described)
    }
    func deleteHouse(_ house: House) async throws {
        try await requireOnline().delete(RecordKey(.house, house.id))
        try await requireLocal().forget(RecordKey(.house, house.id))
    }

    // MARK: Rooms

    /// Works offline: the room is created on the phone and uploads with the next sync.
    func createRoom(in house: House, name value: String) async throws {
        var room = Room(project_id: house.project_id, house_id: house.id, name: try DisplayName.validated(value))
        room.responsible_id = userID
        try await requireLocal().createRoom(room)
    }
    /// Online only, and with the room's `changes_count`, so a rename never overwrites a change made elsewhere unseen.
    func renameRoom(_ room: Room, name value: String) async throws {
        let remote = try requireOnline()
        let name = try DisplayName.validated(value)
        guard let base = storage?.data.base(of: room.id) else {
            throw AppError.message("This room hasn’t uploaded yet. Rename it once it has.")
        }
        guard let row = try await remote.updateRoom(room.id, revision: base.revision, ["name": .string(name)]) else {
            await refresh()
            throw AppError.message("This room was just changed on another device. Check it and rename it again.")
        }
        try await requireLocal().cacheRenamed(room.id, row: row)
    }
    /// Works offline, like everything inside a room.
    func describeRoom(_ room: Room, as value: String) async throws {
        try await requireLocal().describeRoom(room, as: try Self.description(value))
    }
    func deleteRoom(_ room: Room) async throws {
        if storage?.data.isOnServer(room.id) == true {
            try await requireOnline().delete(RecordKey(.room, room.id))
        }
        try await requireLocal().forget(RecordKey(.room, room.id))
    }
    /// Dimensions are metres with at most 4 digits before the point (`numeric(6,2)`); empty means unknown.
    func updateRoomDetails(_ room: Room) async throws {
        for value in [room.height, room.length, room.width].compactMap({ $0 }) {
            guard value > 0, value < 10_000 else {
                throw AppError.message("Use positive dimensions in metres, below 10,000.")
            }
        }
        try await requireLocal().updateRoomDetails(room)
    }

    // MARK: Drawings (used by the AR screen)

    func loadAnnotations(_ room: Room) async throws {
        // The phone's copy is always current; nothing to load.
    }
    func saveDrawing(_ item: Annotation, room: Room) async throws {
        try await requireLocal().saveDrawing(item, in: room)
    }
    func deleteDrawing(_ item: Annotation) async throws {
        try await requireLocal().deleteDrawing(item)
    }
    func uploadAsset(path: String, data: Data, type: String) async throws {
        try await requireLocal().uploadAsset(path: path, data: data, type: type)
    }
}
