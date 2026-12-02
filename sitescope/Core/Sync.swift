import Foundation

// Offline-first sync rules (T-008): rooms are changed on the phone, queued, and uploaded with the room's
// `changes_count` counter they were based on; their content goes to the storage-bucket. These types decide what to
// upload and how to merge; they do no I/O.

/// A JSON value, so records of any type can be compared and merged field by field.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
    public var integer: Int? {
        if case .number(let value) = self, value.rounded() == value { return Int(value) }
        return nil
    }
}
public typealias JSONObject = [String: JSONValue]

/// Converts records to and from field dictionaries.
public enum RecordCoding {
    public static func object<T: Encodable>(_ value: T) throws -> JSONObject {
        let value = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
        guard case .object(let object) = value else { throw SyncError.notARecord }
        return object
    }
    public static func decode<T: Decodable>(_ type: T.Type, from object: JSONObject) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(JSONValue.object(object)))
    }
}

public enum SyncError: Error, Equatable {
    case notARecord
}

/// The record types the app keeps on the phone. Only rooms have a `changes_count` counter, so only rooms are changed
/// offline and queued; projects and houses are changed online and only cached for reading.
public enum SyncEntity: String, Codable, CaseIterable, Sendable {
    case project, house, room

    public var table: String {
        switch self {
        case .project: return "projects"
        case .house: return "houses"
        case .room: return "rooms"
        }
    }
}

/// Identifies one record across types.
public struct RecordKey: Codable, Hashable, Sendable {
    public let entity: SyncEntity
    public let id: UUID
    public init(_ entity: SyncEntity, _ id: UUID) {
        self.entity = entity
        self.id = id
    }
}

/// The `rooms` columns the app writes (DATABASE_API.md, "Updatable columns"), and the ones it sends on insert.
public enum RoomColumns {
    /// The counter every room update raises by one (nullable in the database, 0 for new rooms).
    public static let changesCount = "changes_count"
    public static let editable = ["name", "description", "height", "length", "width", "status"]
    public static let insert = ["id", "house_id", "project_id"] + editable
}

/// What to do when the phone and the server changed the same field since the last sync. H-002 is still open, so the
/// rule is one swappable type.
public protocol ConflictPolicy: Sendable {
    func choose(field: String, local: JSONValue, remote: JSONValue) -> JSONValue
}

/// The default rule: the change that reaches the server last wins. The phone's change is being uploaded now, after
/// the server's, so it wins. What it overwrote is reported as a notice, never dropped silently.
public struct LastChangeWins: ConflictPolicy {
    public init() {}
    public func choose(field: String, local: JSONValue, remote: JSONValue) -> JSONValue { local }
}

public enum FieldMerge {
    /// Three-way merge of a row's `fields`: only the phone changed it → the phone's value; only the server →
    /// the server's; both → `policy`. `base` is the row the phone last saw, nil for a row it created.
    public static func merge(
        _ fields: [String], base: JSONObject?, local: JSONObject, remote: JSONObject,
        policy: ConflictPolicy = LastChangeWins()
    ) -> (merged: JSONObject, conflicts: [String]) {
        var merged = remote
        var conflicts: [String] = []
        for field in fields {
            let mine = local[field] ?? .null
            let theirs = remote[field] ?? .null
            let changedHere = base.map { ($0[field] ?? .null) != mine } ?? true
            guard changedHere, mine != theirs else { continue }
            if let base, (base[field] ?? .null) != theirs {
                merged[field] = policy.choose(field: field, local: mine, remote: theirs)
                conflicts.append(field)
            } else {
                merged[field] = mine
            }
        }
        return (merged, conflicts)
    }
}

/// One room waiting to upload: its row, its content file and its files. At most one entry per room.
public struct OutboxItem: Codable, Equatable, Identifiable, Sendable {
    public var id: RecordKey { key }
    public let key: RecordKey
    /// Attempts that failed for a reason other than being offline.
    public var failures: Int = 0
    /// Set when the server refused the change; the user can retry it.
    public var lastError: String?
    public init(room: UUID) { key = RecordKey(.room, room) }
}

public enum Outbox {
    /// Queues a room without duplicates; a new change clears an earlier refusal, so it is tried again.
    public static func enqueue(room: UUID, into queue: inout [OutboxItem]) {
        if let i = queue.firstIndex(where: { $0.key.id == room }) {
            queue[i].failures = 0
            queue[i].lastError = nil
        } else {
            queue.append(OutboxItem(room: room))
        }
    }
}

/// Something sync resolved on the user's behalf, shown until they dismiss it.
public struct SyncNotice: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String
    public init(text: String, date: Date = Date()) {
        id = UUID()
        self.date = date
        self.text = text
    }
}

/// How far one record is on its way to the server.
public enum ItemSyncState: Equatable, Sendable {
    case synced
    case waiting
    case failed(String)
}
