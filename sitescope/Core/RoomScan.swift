import Foundation

/// A room's scan data in the storage-bucket: its coordinate system, the scanned surfaces, the scan photo and the
/// drawings placed in the scan. Everything else about a room is a database column. One JSON file per room revision
/// (`StoragePaths.scanData`), never overwritten.
public struct RoomScan: Codable, Equatable, Sendable {
    public var coordinate_id: UUID
    public var spatial_version: Int = 1
    public var map_path: String?
    public var scan_guide_jpeg: String?
    public var surfaces: [SurfacePatch]?
    public var drawings: [Annotation] = []

    public init(coordinate_id: UUID) { self.coordinate_id = coordinate_id }
    /// The scan of `room` with the drawings placed in it.
    public init(room: Room, drawings: [Annotation]) {
        coordinate_id = room.coordinate_id
        spatial_version = room.spatial_version
        map_path = room.map_path
        scan_guide_jpeg = room.scan_guide_jpeg
        surfaces = room.surfaces
        self.drawings = drawings.filter { $0.room_id == room.id }.sorted { $0.id.uuidString < $1.id.uuidString }
    }
    /// Writes the scan's fields into `room`; drawings are kept separately.
    public func apply(to room: inout Room) {
        room.coordinate_id = coordinate_id
        room.spatial_version = spatial_version
        room.map_path = map_path
        room.scan_guide_jpeg = scan_guide_jpeg
        room.surfaces = surfaces
    }

    private enum CodingKeys: String, CodingKey {
        case coordinate_id, spatial_version, map_path, scan_guide_jpeg, surfaces, drawings
    }
    /// Missing optional fields keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        coordinate_id = try c.decode(UUID.self, forKey: .coordinate_id)
        spatial_version = try c.decodeIfPresent(Int.self, forKey: .spatial_version) ?? 1
        map_path = try c.decodeIfPresent(String.self, forKey: .map_path)
        scan_guide_jpeg = try c.decodeIfPresent(String.self, forKey: .scan_guide_jpeg)
        surfaces = try c.decodeIfPresent([SurfacePatch].self, forKey: .surfaces)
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

    /// Images have one fixed name per project, house and room, because no database column points at them; a new
    /// image replaces the old one.
    public static func projectImage(_ project: UUID) -> String { "\(self.project(project))/image.jpg" }
    public static func houseImage(_ house: UUID, in project: UUID) -> String {
        "\(self.house(house, in: project))/image.jpg"
    }
    public static func roomImage(_ room: Room) -> String { "\(self.room(room))/image.jpg" }
    /// Whether `path` is one of the fixed image names, which uploads replace.
    public static func isImage(_ path: String) -> Bool { path.hasSuffix("/image.jpg") }
    /// Scan files get a new name for every scan; the scan data file points at the current one.
    public static func scan(_ room: Room) -> String { "\(self.room(room))/scan-\(id(UUID())).worldmap" }
    public static func photo(_ room: Room) -> String { "\(self.room(room))/photo-\(id(UUID())).png" }
    /// The folder of a project, house or room.
    public static func folder(of scope: AccessScope) -> String {
        switch scope {
        case .project(let project): return self.project(project.id)
        case .house(let project, let house): return self.house(house.id, in: project.id)
        case .room(_, _, let room): return self.room(room)
        }
    }
    /// A comment's photo or voice message, next to the place's other files. The database lets everyone who may
    /// comment there upload exactly these names (`is_comment_file`).
    public static func commentFile(_ scope: AccessScope, comment: UUID, kind: CommentAttachment) -> String {
        "\(folder(of: scope))/comment-\(id(comment)).\(kind.fileExtension)"
    }
    /// The scan data file of one room revision.
    public static func scanData(_ room: Room, revision: Int) -> String { "\(self.room(room))/scan-\(revision).json" }
}

/// Three-way merge of a room's scan data: `base` is the version the phone last downloaded (nil if the room never
/// reached the server), `local` the phone's, `remote` the server's current one.
public enum ScanMerge {
    public struct Result: Equatable, Sendable {
        public var scan: RoomScan
        /// What was decided on the user's behalf, for notices.
        public var resolved: [String]
        /// The phone has a new scan, but the server already has a different one.
        public var keepScanAsNewRoom: Bool
    }

    public static func merge(
        base: RoomScan?, local: RoomScan, remote: RoomScan, policy: ConflictPolicy = LastChangeWins()
    ) -> Result {
        if local.map_path != base?.map_path, let theirs = remote.map_path, theirs != local.map_path {
            return Result(scan: remote, resolved: [], keepScanAsNewRoom: true)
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
        merged.drawings = mergeDrawings(
            base: base?.drawings, local: local.drawings, remote: remote.drawings, policy, &resolved)
        return Result(scan: merged, resolved: resolved, keepScanAsNewRoom: false)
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
