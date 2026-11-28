import Foundation

/// What a room keeps in the storage-bucket instead of database columns: the description, the scan, the room's
/// image and its drawings. One JSON file per room revision (`StoragePaths.content`), never overwritten.
public struct RoomContent: Codable, Equatable, Sendable {
    public var description: String = ""
    public var coordinate_id: UUID
    public var spatial_version: Int = 1
    public var map_path: String?
    public var scan_guide_jpeg: String?
    public var surfaces: [SurfacePatch]?
    public var image_path: String?
    public var drawings: [Annotation] = []

    public init(coordinate_id: UUID) { self.coordinate_id = coordinate_id }
    /// The content of `room` with the drawings placed in it.
    public init(room: Room, drawings: [Annotation]) {
        description = room.description
        coordinate_id = room.coordinate_id
        spatial_version = room.spatial_version
        map_path = room.map_path
        scan_guide_jpeg = room.scan_guide_jpeg
        surfaces = room.surfaces
        image_path = room.image_path
        self.drawings = drawings.filter { $0.room_id == room.id }.sorted { $0.id.uuidString < $1.id.uuidString }
    }
    /// Writes the content's fields into `room`; drawings are kept separately.
    public func apply(to room: inout Room) {
        room.description = description
        room.coordinate_id = coordinate_id
        room.spatial_version = spatial_version
        room.map_path = map_path
        room.scan_guide_jpeg = scan_guide_jpeg
        room.surfaces = surfaces
        room.image_path = image_path
    }

    private enum CodingKeys: String, CodingKey {
        case description, coordinate_id, spatial_version, map_path, scan_guide_jpeg, surfaces, image_path, drawings
    }
    /// Files written by older app versions lack fields; missing ones keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        coordinate_id = try c.decode(UUID.self, forKey: .coordinate_id)
        spatial_version = try c.decodeIfPresent(Int.self, forKey: .spatial_version) ?? 1
        map_path = try c.decodeIfPresent(String.self, forKey: .map_path)
        scan_guide_jpeg = try c.decodeIfPresent(String.self, forKey: .scan_guide_jpeg)
        surfaces = try c.decodeIfPresent([SurfacePatch].self, forKey: .surfaces)
        image_path = try c.decodeIfPresent(String.self, forKey: .image_path)
        drawings = try c.decodeIfPresent([Annotation].self, forKey: .drawings) ?? []
    }
}

/// Where files live in the storage-bucket. Projects, houses and rooms each have a folder; the folders follow the
/// hierarchy, so access rules can be read from the path.
public enum StoragePaths {
    private static func id(_ value: UUID) -> String { value.uuidString.lowercased() }
    public static func project(_ project: UUID) -> String { id(project) }
    public static func house(_ house: UUID, in project: UUID) -> String { "\(id(project))/\(id(house))" }
    public static func room(_ room: Room) -> String { "\(house(room.house_id, in: room.project_id))/\(id(room.id))" }

    /// Project and house images have one fixed name, because no database column could point at a newer one.
    public static func projectImage(_ project: UUID) -> String { "\(self.project(project))/image.jpg" }
    public static func houseImage(_ house: UUID, in project: UUID) -> String {
        "\(self.house(house, in: project))/image.jpg"
    }
    /// Room files get a new name for every version; the room's content file points at the current one.
    public static func roomImage(_ room: Room) -> String { "\(self.room(room))/image-\(id(UUID())).jpg" }
    public static func scan(_ room: Room) -> String { "\(self.room(room))/scan-\(id(UUID())).worldmap" }
    public static func photo(_ room: Room) -> String { "\(self.room(room))/photo-\(id(UUID())).png" }
    /// The content file of one room revision.
    public static func content(_ room: Room, revision: Int) -> String { "\(self.room(room))/room-\(revision).json" }
}

/// Three-way merge of a room's content: `base` is the version the phone last downloaded (nil if the room never
/// reached the server), `local` the phone's, `remote` the server's current one.
public enum ContentMerge {
    public struct Result: Equatable, Sendable {
        public var content: RoomContent
        /// What was decided on the user's behalf, for notices.
        public var resolved: [String]
        /// The phone has a new scan, but the server already has a different one.
        public var keepScanAsNewRoom: Bool
    }

    public static func merge(
        base: RoomContent?, local: RoomContent, remote: RoomContent, policy: ConflictPolicy = LastChangeWins()
    ) -> Result {
        if local.map_path != base?.map_path, let theirs = remote.map_path, theirs != local.map_path {
            return Result(content: remote, resolved: [], keepScanAsNewRoom: true)
        }
        var merged = remote
        var resolved: [String] = []
        // A scan, once on the server, stays as it is.
        if remote.map_path == nil {
            merged.coordinate_id = local.coordinate_id
            merged.spatial_version = local.spatial_version
            merged.map_path = local.map_path
            merged.scan_guide_jpeg = local.scan_guide_jpeg
            merged.surfaces = local.surfaces
        }
        func field<T: Equatable & Encodable>(_ name: String, _ path: WritableKeyPath<RoomContent, T>) {
            let mine = local[keyPath: path]
            let theirs = remote[keyPath: path]
            let changedHere = base.map { $0[keyPath: path] != mine } ?? true
            guard changedHere, mine != theirs else { return }
            let changedThere = base.map { $0[keyPath: path] != theirs } ?? false
            if changedThere {
                merged[keyPath: path] = choose(name, mine, theirs, policy)
                resolved.append("Both changed the \(name); your version was kept.")
            } else {
                merged[keyPath: path] = mine
            }
        }
        field("description", \.description)
        field("room image", \.image_path)
        merged.drawings = mergeDrawings(
            base: base?.drawings, local: local.drawings, remote: remote.drawings, policy, &resolved)
        return Result(content: merged, resolved: resolved, keepScanAsNewRoom: false)
    }

    private static func choose<T: Encodable>(_ name: String, _ mine: T, _ theirs: T, _ policy: ConflictPolicy) -> T {
        guard let a = try? JSONValue.encoding(mine), let b = try? JSONValue.encoding(theirs) else { return mine }
        return policy.choose(field: name, local: a, remote: b) == a ? mine : theirs
    }

    /// Per drawing: added on either side stays; changed on one side takes that side; changed on both goes to the
    /// policy; deleted on one side and changed on the other stays (an edit beats a delete).
    private static func mergeDrawings(
        base: [Annotation]?, local: [Annotation], remote: [Annotation], _ policy: ConflictPolicy,
        _ resolved: inout [String]
    ) -> [Annotation] {
        let before = Dictionary(uniqueKeysWithValues: (base ?? []).map { ($0.id, $0) })
        let mine = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let theirs = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var result: [Annotation] = []
        for id in Set(mine.keys).union(theirs.keys).sorted(by: { $0.uuidString < $1.uuidString }) {
            let b = before[id]
            switch (mine[id], theirs[id]) {
            case (let l?, let r?):
                if l == r || l == b {
                    result.append(r)
                } else if r == b {
                    result.append(l)
                } else {
                    result.append(choose("drawing", l, r, policy))
                    resolved.append("A drawing was changed on two devices; your version was kept.")
                }
            case (let l?, nil):
                if b == nil {
                    result.append(l)  // Added on this phone.
                } else if l != b {
                    result.append(l)
                    resolved.append("A drawing deleted on another device was kept, because you changed it.")
                }
            case (nil, let r?):
                if b == nil {
                    result.append(r)  // Added on another device.
                } else if r != b {
                    result.append(r)
                    resolved.append("A drawing you deleted was kept, because it was changed on another device.")
                }
            case (nil, nil):
                break
            }
        }
        return result
    }
}

extension JSONValue {
    /// Any encodable value as JSON, for comparing values of different types the same way.
    public static func encoding<T: Encodable>(_ value: T) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
    }
}
