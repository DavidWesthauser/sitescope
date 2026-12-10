import Foundation

/// Request bodies for the rights RPCs and admin tables in docs/DATABASE_API.md. Synced records are sent as field
/// dictionaries by `SupabaseService`. Optional values are sent as `null`, never left out, so clearing a field works and
/// RPCs get every argument.

struct ResponsibleUpdate: Encodable {
    let responsible_id: UUID
}

/// `p`, `h`, `r` of `scope_level` and `grant_access`; the design gives `scope_level` no defaults.
struct ScopeArguments: Encodable {
    let scope: AccessScope
    private enum Keys: String, CodingKey { case p, h, r }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(scope.project.id, forKey: .p)
        try c.encode(scope.houseID, forKey: .h)
        try c.encode(scope.roomID, forKey: .r)
    }
}

struct GrantArguments: Encodable {
    let email: String
    let role: AccessRole
    let scope: AccessScope
    private enum Keys: String, CodingKey { case target_email, new_role }
    func encode(to encoder: Encoder) throws {
        try ScopeArguments(scope: scope).encode(to: encoder)
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(email, forKey: .target_email)
        try c.encode(role, forKey: .new_role)
    }
}
