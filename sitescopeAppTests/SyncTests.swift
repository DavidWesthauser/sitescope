import XCTest
import simd

#if canImport(sitescopeCore)
    @testable import sitescopeCore
#else
    @testable import sitescope
#endif

/// A server like the planned database: projects and houses as they are, rooms with a `changes_count` counter that a
/// write must name, and a storage-bucket for room files.
@MainActor final class FakeServer: RemoteSyncing {
    var rows: [RecordKey: JSONObject] = [:]
    var files: [String: Data] = [:]
    var offline = false
    var refuseRooms = false
    private(set) var roomInserts = 0

    private func checkOnline() throws { if offline { throw URLError(.notConnectedToInternet) } }
    func fetchAll(_ entity: SyncEntity) async throws -> [JSONObject] {
        try checkOnline()
        return rows.filter { $0.key.entity == entity }.map(\.value)
    }
    func fetchRoom(_ id: UUID) async throws -> JSONObject? {
        try checkOnline()
        return rows[RecordKey(.room, id)]
    }
    func insertRoom(_ fields: JSONObject) async throws -> JSONObject {
        try checkOnline()
        guard !refuseRooms else { throw HTTPFailure(status: 403, message: "Not allowed.") }
        guard case .string(let text)? = fields["id"], let id = UUID(uuidString: text) else {
            throw HTTPFailure(status: 400, message: "No id.")
        }
        guard rows[RecordKey(.room, id)] == nil else { throw HTTPFailure(status: 409, message: "Duplicate key.") }
        var row = fields
        row[RoomColumns.changesCount] = .number(0)  // The database default.
        rows[RecordKey(.room, id)] = row
        roomInserts += 1
        return row
    }
    func updateRoom(_ id: UUID, revision: Int, _ fields: JSONObject) async throws -> JSONObject? {
        try checkOnline()
        guard !refuseRooms else { throw HTTPFailure(status: 403, message: "Not allowed.") }
        guard var row = rows[RecordKey(.room, id)], row[RoomColumns.changesCount]?.integer == revision else {
            return nil
        }
        row.merge(fields) { _, new in new }
        row[RoomColumns.changesCount] = .number(Double(revision + 1))
        rows[RecordKey(.room, id)] = row
        return row
    }
    func upload(path: String, data: Data, type: String, overwrite: Bool) async throws {
        try checkOnline()
        if files[path] == nil || overwrite { files[path] = data }
    }
    func download(path: String) async throws -> Data? {
        try checkOnline()
        return files[path]
    }

    func addProjectAndHouse() -> (Project, House) {
        let project = Project(name: "Site")
        let house = House(project_id: project.id, name: "House")
        rows[RecordKey(.project, project.id)] = try! RecordCoding.object(project)
        rows[RecordKey(.house, house.id)] = try! RecordCoding.object(house)
        return (project, house)
    }
    /// Another phone saves the room: new row fields and, if given, a new scan data file; `changes_count` rises.
    func saveElsewhere(_ room: Room, row fields: JSONObject = [:], scan: RoomScan? = nil) throws {
        let key = RecordKey(.room, room.id)
        guard var row = rows[key] else { return }
        let next = (row[RoomColumns.changesCount]?.integer ?? 0) + 1
        row.merge(fields) { _, new in new }
        row[RoomColumns.changesCount] = .number(Double(next))
        rows[key] = row
        if let scan { files[StoragePaths.scanData(room, revision: next)] = try JSONEncoder().encode(scan) }
    }
    func scan(of room: Room) throws -> RoomScan? {
        let revision = rows[RecordKey(.room, room.id)]?[RoomColumns.changesCount]?.integer ?? 0
        return try files[StoragePaths.scanData(room, revision: revision)].map {
            try JSONDecoder().decode(RoomScan.self, from: $0)
        }
    }
}

/// The offline rules: rooms change on the phone and are queued; conflicts are found with `changes_count` and merged
/// per field and per drawing; an edit beats a delete; a scan on the server is never overwritten; refused changes
/// can be retried; projects and houses are taken over from the server; accounts stay apart.
@MainActor final class SyncTests: XCTestCase {
    private var file: URL!
    private var server: FakeServer!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("data.json")
        server = FakeServer()
    }

    private func phone() throws -> (LocalDataStore, LocalRepository, SyncService) {
        let storage = try LocalDataStore(fileURL: file)
        return (storage, LocalRepository(storage: storage), SyncService(storage: storage, remote: server))
    }
    private func line(in room: Room, at x: Float) -> Annotation {
        Annotation(
            room: room, kind: .line, pose: .identity, points: [Point3(SIMD3(x, 0, 0)), Point3(SIMD3(x + 1, 0, 0))])
    }
    /// A room that is on the server, scanned, with the phone in step.
    private func syncedRoom(scanned: Bool = true) async throws -> (LocalDataStore, LocalRepository, SyncService, Room) {
        let (_, house) = server.addProjectAndHouse()
        let (storage, repository, engine) = try phone()
        await engine.sync()
        var room = Room(project_id: house.project_id, house_id: house.id, name: "Kitchen")
        try await repository.createRoom(room)
        if scanned {
            room.map_path = StoragePaths.scan(room)
            try await repository.uploadAsset(
                path: room.map_path!, data: Data([1, 2]), type: "application/octet-stream")
            try await repository.publishRoom(room)
        }
        await engine.sync()
        XCTAssertTrue(storage.data.outbox.isEmpty)
        return (storage, repository, engine, try current(room, in: storage))
    }
    private func current(_ room: Room, in storage: LocalDataStore) throws -> Room {
        try XCTUnwrap(storage.data.rooms.first { $0.id == room.id })
    }

    func testOfflineRoomWorkWaitsSurvivesRelaunchAndUploads() async throws {
        let (_, house) = server.addProjectAndHouse()
        let room: Room
        do {
            let (storage, repository, engine) = try phone()
            await engine.sync()  // Projects and houses arrive for offline reading.
            XCTAssertEqual(storage.data.houses.map(\.id), [house.id])
            server.offline = true
            room = Room(project_id: house.project_id, house_id: house.id, name: "Kitchen")
            try await repository.createRoom(room)
            var sized = room
            sized.length = 4
            sized.width = 3
            sized.status = .inProgress
            try await repository.updateRoomDetails(sized)
            try await repository.setRoomImage(room, data: Data([0xff, 0xd8, 1]))
            try await repository.describeRoom(room, as: "Tiles first")
            await engine.sync()
            XCTAssertTrue(engine.isOffline)
            XCTAssertEqual(storage.data.outbox.count, 1, "One queue entry per room, nothing lost or blocked")
        }
        // The app was killed; a new launch reads the same file and uploads.
        server.offline = false
        let (storage, _, engine) = try phone()
        XCTAssertEqual(storage.data.outbox.count, 1)
        await engine.sync()
        XCTAssertTrue(storage.data.outbox.isEmpty)
        let row = try XCTUnwrap(server.rows[RecordKey(.room, room.id)])
        XCTAssertEqual(row["status"], .string("in_progress"))
        XCTAssertEqual(row["length"], .number(4))
        XCTAssertEqual(row["description"], .string("Tiles first"), "The description is a column of the row")
        XCTAssertEqual(server.files[StoragePaths.roomImage(room)], Data([0xff, 0xd8, 1]), "The image is only a file")
    }

    func testRowAndScanChangedOnDifferentDevicesAreBothKept() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        try server.saveElsewhere(room, row: ["height": .number(2.5)], scan: RoomScan(room: room, drawings: []))
        let mine = line(in: room, at: 0)
        try await repository.saveDrawing(mine, in: room)
        await engine.sync()
        XCTAssertEqual(server.rows[RecordKey(.room, room.id)]?["height"], .number(2.5))
        XCTAssertEqual(try server.scan(of: room)?.drawings.map(\.id), [mine.id])
        XCTAssertEqual(try current(room, in: storage).height, 2.5)
        XCTAssertTrue(storage.data.notices.isEmpty, "Nothing was overwritten, so nothing to report")
    }

    func testSameFieldChangedOnBothDevicesLastChangeWinsAndIsReported() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        try server.saveElsewhere(room, row: ["status": .string("built")])
        var mine = room
        mine.status = .inProgress
        try await repository.updateRoomDetails(mine)
        await engine.sync()
        XCTAssertEqual(server.rows[RecordKey(.room, room.id)]?["status"], .string("in_progress"))
        XCTAssertEqual(storage.data.notices.count, 1, "The overwritten change is never dropped silently")
    }

    func testDrawingsAddedOnBothDevicesAreAllKept() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        let theirs = line(in: room, at: 5)
        try server.saveElsewhere(room, scan: RoomScan(room: room, drawings: [theirs]))
        let mine = line(in: room, at: 0)
        try await repository.saveDrawing(mine, in: room)
        await engine.sync()
        let ids = Set(try XCTUnwrap(server.scan(of: room)).drawings.map(\.id))
        XCTAssertEqual(ids, [theirs.id, mine.id])
        XCTAssertEqual(Set(storage.data.drawings.map(\.id)), [theirs.id, mine.id])
    }

    func testDrawingChangedHereButDeletedElsewhereIsKept() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        var drawing = line(in: room, at: 0)
        try await repository.saveDrawing(drawing, in: room)
        await engine.sync()
        try server.saveElsewhere(room, scan: RoomScan(room: room, drawings: []))  // Deleted on the other phone.
        drawing.pose = try Pose(
            simd_float4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(1, 0, 0, 1)))
        try await repository.saveDrawing(drawing, in: try current(room, in: storage))
        await engine.sync()
        XCTAssertEqual(try server.scan(of: room)?.drawings.map(\.id), [drawing.id], "An edit beats a delete")
        XCTAssertEqual(storage.data.notices.count, 1)
    }

    func testRoomDeletedElsewhereWhileEditedHereComesBack() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        server.rows[RecordKey(.room, room.id)] = nil
        let drawing = line(in: room, at: 0)
        try await repository.saveDrawing(drawing, in: room)
        await engine.sync()
        XCTAssertNotNil(server.rows[RecordKey(.room, room.id)])
        XCTAssertEqual(try server.scan(of: room)?.drawings.map(\.id), [drawing.id])
        XCTAssertEqual(storage.data.notices.count, 1)
    }

    /// A room cannot come back without its house: if the house (or project) was deleted elsewhere, the waiting
    /// room goes, and the user is told that the changes couldn't be kept.
    func testWaitingRoomOfADeletedHouseIsRemovedWithANotice() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        server.offline = true
        var sized = room
        sized.length = 4
        try await repository.updateRoomDetails(sized)
        server.offline = false
        server.rows[RecordKey(.house, room.house_id)] = nil
        server.rows[RecordKey(.room, room.id)] = nil
        server.refuseRooms = true  // Recreating fails: the house is gone.
        await engine.sync()
        XCTAssertNil(storage.data.rooms.first { $0.id == room.id })
        XCTAssertTrue(storage.data.outbox.isEmpty, "Nothing is left that could never upload")
        XCTAssertEqual(storage.data.notices.count, 1)
    }

    func testServerScanStaysAndThePhonesScanBecomesANewRoomWithItsDrawings() async throws {
        let (storage, repository, engine, room) = try await syncedRoom(scanned: false)
        var elsewhere = RoomScan(room: room, drawings: [])
        elsewhere.map_path = "\(StoragePaths.room(room))/scan-elsewhere.worldmap"
        try server.saveElsewhere(room, scan: elsewhere)
        var scanned = room
        scanned.map_path = StoragePaths.scan(room)
        try await repository.uploadAsset(
            path: scanned.map_path!, data: Data([1, 2, 3]), type: "application/octet-stream")
        try await repository.publishRoom(scanned)
        let drawing = line(in: scanned, at: 0)
        try await repository.saveDrawing(drawing, in: scanned)
        await engine.sync()

        XCTAssertEqual(try current(room, in: storage).map_path, elsewhere.map_path, "The server's scan stays")
        let copy = try XCTUnwrap(storage.data.rooms.first { $0.name == "Kitchen (new scan)" })
        XCTAssertEqual(
            copy.coordinate_id, scanned.coordinate_id, "Drawings keep the coordinate system they were placed in")
        XCTAssertNotNil(server.rows[RecordKey(.room, copy.id)], "The phone's scan reached the server as a new room")
        XCTAssertEqual(storage.data.drawings.first { $0.id == drawing.id }?.room_id, copy.id)
        XCTAssertNotNil(copy.map_path.flatMap { server.files[$0] }, "The scan file went up for the new room")
        XCTAssertEqual(storage.data.notices.count, 1)
    }

    func testRefusedChangeIsMarkedFailedUntilRetried() async throws {
        let (storage, repository, engine, room) = try await syncedRoom()
        server.refuseRooms = true
        var sized = room
        sized.length = 5
        try await repository.updateRoomDetails(sized)
        await engine.sync()
        XCTAssertEqual(storage.data.outbox.first?.lastError, "Not allowed.")
        await engine.sync()
        XCTAssertEqual(storage.data.outbox.first?.failures, 1, "A failed change is not retried on its own")
        server.refuseRooms = false
        await engine.retry(room.id)
        XCTAssertTrue(storage.data.outbox.isEmpty)
        XCTAssertEqual(server.rows[RecordKey(.room, room.id)]?["length"], .number(5))
    }

    func testServerChangesArriveAndRemovedRecordsDisappear() async throws {
        let (storage, _, engine, room) = try await syncedRoom()
        let theirs = line(in: room, at: 2)
        try server.saveElsewhere(
            room, row: ["status": .string("built")], scan: RoomScan(room: room, drawings: [theirs]))
        await engine.sync()
        XCTAssertEqual(try current(room, in: storage).status, .built)
        XCTAssertEqual(storage.data.drawings.map(\.id), [theirs.id])
        server.rows[RecordKey(.house, room.house_id)] = nil
        server.rows[RecordKey(.room, room.id)] = nil
        await engine.sync()
        XCTAssertNil(storage.data.rooms.first { $0.id == room.id })
        XCTAssertTrue(storage.data.houses.isEmpty)
    }

    /// Images keep one name per room, so a new one replaces the old one in the storage-bucket.
    func testNewRoomImageReplacesTheOldOne() async throws {
        let (_, repository, engine, room) = try await syncedRoom(scanned: false)
        try await repository.setRoomImage(room, data: Data([1]))
        await engine.sync()
        try await repository.setRoomImage(room, data: Data([2]))
        await engine.sync()
        XCTAssertEqual(server.files[StoragePaths.roomImage(room)], Data([2]))
    }

    func testEachAccountHasItsOwnCopy() async throws {
        let root = file.deletingLastPathComponent()
        let first = LocalDataStore.accountFile(for: UUID(), in: root)
        let second = LocalDataStore.accountFile(for: UUID(), in: root)
        XCTAssertNotEqual(first, second)
        let repository = LocalRepository(storage: try LocalDataStore(fileURL: first))
        try await repository.createRoom(Room(project_id: UUID(), house_id: UUID(), name: "Only mine"))
        XCTAssertTrue(try LocalDataStore(fileURL: second).data.rooms.isEmpty)
    }
}
