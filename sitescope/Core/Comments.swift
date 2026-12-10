import Foundation

/// A `comments` row (DATABASE_API.md): text, a photo and/or a voice message on a project, house or room, optionally
/// as a reply (`parent_id`) in the same place. The server sets `author_id` and `created_at`; only admins hide
/// comments (`set_comment_hidden`), and nobody edits one.
public struct Comment: Codable, Identifiable, Equatable, Sendable {
    public struct Author: Codable, Equatable, Sendable {
        public let display_name: String
    }
    public let id: UUID
    public let author_id: UUID
    public let project_id: UUID
    public let house_id: UUID?
    public let room_id: UUID?
    public let parent_id: UUID?
    public let body: String?
    public let image_path: String?
    public let audio_path: String?
    public let is_hidden: Bool
    public let created_at: Date
    /// The author's profile, embedded by the query.
    public let author: Author?

    public init(
        id: UUID = UUID(), author_id: UUID, project_id: UUID, house_id: UUID? = nil, room_id: UUID? = nil,
        parent_id: UUID? = nil, body: String?, image_path: String? = nil, audio_path: String? = nil,
        is_hidden: Bool = false, created_at: Date = Date(), author: Author? = nil
    ) {
        self.id = id
        self.author_id = author_id
        self.project_id = project_id
        self.house_id = house_id
        self.room_id = room_id
        self.parent_id = parent_id
        self.body = body
        self.image_path = image_path
        self.audio_path = audio_path
        self.is_hidden = is_hidden
        self.created_at = created_at
        self.author = author
    }

    private enum CodingKeys: String, CodingKey {
        case id, author_id, project_id, house_id, room_id, parent_id, body, image_path, audio_path, is_hidden
        case created_at, author
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        author_id = try c.decode(UUID.self, forKey: .author_id)
        project_id = try c.decode(UUID.self, forKey: .project_id)
        house_id = try c.decodeIfPresent(UUID.self, forKey: .house_id)
        room_id = try c.decodeIfPresent(UUID.self, forKey: .room_id)
        parent_id = try c.decodeIfPresent(UUID.self, forKey: .parent_id)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        image_path = try c.decodeIfPresent(String.self, forKey: .image_path)
        audio_path = try c.decodeIfPresent(String.self, forKey: .audio_path)
        is_hidden = try c.decodeIfPresent(Bool.self, forKey: .is_hidden) ?? false
        created_at = try CommentDate.parse(c.decode(String.self, forKey: .created_at))
        author = try c.decodeIfPresent(Author.self, forKey: .author)
    }
}

/// Postgres timestamps come with or without fractional seconds.
enum CommentDate {
    static func parse(_ text: String) throws -> Date {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text) { return date }
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Not a timestamp: \(text)"))
    }
}

/// What can be attached to a comment besides text.
public enum CommentAttachment: Sendable {
    case photo, voice
    public var fileExtension: String { self == .photo ? "jpg" : "m4a" }
    public var contentType: String { self == .photo ? "image/jpeg" : "audio/mp4" }
}

/// The rules of the `comments` table, so the app only offers what the database allows.
public enum CommentRules {
    /// `comments.body` holds 1 to 2000 characters after trimming.
    public static let maximumLength = 2000

    /// The trimmed text, or nil when it is empty or too long.
    public static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > maximumLength ? nil : trimmed
    }
    /// A comment needs text, a photo or a voice message (`comments_check1`); text that is there must fit.
    public static func canPost(_ text: String, hasAttachment: Bool) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? hasAttachment : trimmed.count <= maximumLength
    }
    /// Everyone who can see a place can comment there, view-only people included (`comment_insert`: level ≥ 1).
    public static func canWrite(level: AccessLevel) -> Bool { level.canView }
    /// Authors delete their own comments; the responsible person deletes any (`comment_delete`).
    public static func canDelete(_ comment: Comment, by user: UUID?, level: AccessLevel) -> Bool {
        (comment.author_id == user && level.canView) || level.canManage
    }

    /// One thread per top-level comment, oldest first, with its replies (also replies to replies) oldest first.
    /// A reply whose parent the reader can't see (hidden) is shown as a top-level comment, so it doesn't vanish.
    public static func threads(_ comments: [Comment]) -> [(comment: Comment, replies: [Comment])] {
        let byID = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        func root(of comment: Comment) -> UUID {
            var current = comment
            var seen: Set<UUID> = [current.id]
            while let parent = current.parent_id.flatMap({ byID[$0] }), seen.insert(parent.id).inserted {
                current = parent
            }
            return current.id
        }
        let sorted = comments.sorted { ($0.created_at, $0.id.uuidString) < ($1.created_at, $1.id.uuidString) }
        var replies: [UUID: [Comment]] = [:]
        var roots: [Comment] = []
        for comment in sorted {
            let top = root(of: comment)
            if top == comment.id { roots.append(comment) } else { replies[top, default: []].append(comment) }
        }
        return roots.map { ($0, replies[$0.id] ?? []) }
    }
}
