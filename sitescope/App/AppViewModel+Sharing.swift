import Foundation

/// Comments, sharing, responsibility and administration. All online only.
extension AppViewModel {
    // MARK: Comments

    func commentCount(on scope: AccessScope) async throws -> Int {
        try await requireOnline().commentCount(on: scope)
    }
    func comments(on scope: AccessScope) async throws -> [Comment] {
        try await requireOnline().comments(on: scope)
    }
    /// Posts text, a photo (JPEG) and/or a voice message (M4A).
    func addComment(
        _ text: String, photo: Data? = nil, voice: Data? = nil, on scope: AccessScope,
        replyingTo parent: Comment? = nil
    ) async throws {
        guard CommentRules.canPost(text, hasAttachment: photo != nil || voice != nil) else {
            throw AppError.message("Write between 1 and \(CommentRules.maximumLength) characters.")
        }
        try await CommentService(remote: requireOnline()).post(
            CommentRules.normalized(text), photo: photo, voice: voice, on: scope, replyingTo: parent?.id)
    }
    func deleteComment(_ comment: Comment) async throws {
        try await CommentService(remote: requireOnline()).delete(comment)
    }
    /// A comment's photo or voice message, or nil if it is gone.
    func commentFile(_ path: String) async throws -> Data? {
        try await requireOnline().download(path: path)
    }
    func setCommentHidden(_ comment: Comment, hidden: Bool) async throws {
        try await requireOnline().setCommentHidden(comment.id, hidden: hidden)
    }

    // MARK: Sharing and responsibility

    func grants(on scope: AccessScope) async throws -> [AccessGrant] {
        try await requireOnline().grants(on: scope)
    }
    func grant(_ role: AccessRole, on scope: AccessScope, toEmail email: String) async throws {
        try await changingAccess { try await requireOnline().grant(role, on: scope, toEmail: email) }
    }
    func revoke(_ grant: AccessGrant) async throws {
        try await changingAccess { try await requireOnline().revoke(grant) }
    }
    /// Changes the role of someone who already has access here. `grant_access` adds or replaces a grant by email
    /// and the app cannot see other people's emails, so the caller confirms the person's email. If it belongs to
    /// someone else, whatever the call added or changed for that account is undone and nothing changes.
    func changeRole(
        of existing: AccessGrant, to role: AccessRole, on scope: AccessScope, confirmingEmail email: String
    ) async throws {
        try await changingAccess {
            let remote = try requireOnline()
            let before = try await remote.grants(on: scope)
            try await remote.grant(role, on: scope, toEmail: email)
            let after = try await remote.grants(on: scope)
            if after.first(where: { $0.user_id == existing.user_id })?.role == role { return }
            for other in after where other.user_id != existing.user_id {
                if let old = before.first(where: { $0.user_id == other.user_id }) {
                    if old.role != other.role { try await remote.grant(old.role, on: scope, toEmail: email) }
                } else {
                    try await remote.revoke(other)
                }
            }
            throw AppError.message("This email belongs to another account. Nothing was changed.")
        }
    }
    /// Who may become responsible for a scope: everyone the project is shared with (any role, any house or room in
    /// it), the responsible people above it, and whoever is responsible now. Nobody outside the project.
    func responsibleCandidates(for scope: AccessScope) async throws -> [Profile] {
        let grants = try await requireOnline().projectGrants(scope.project.id)
        var people = Set(grants.map(\.user_id))
        people.insert(scope.project.responsible_id ?? UUID())
        if case .room(_, let house, let room) = scope {
            people.insert(house.responsible_id ?? UUID())
            people.insert(room.responsible_id ?? UUID())
        }
        if case .house(_, let house) = scope { people.insert(house.responsible_id ?? UUID()) }
        return profiles.filter { people.contains($0.user_id) && $0.is_active }
    }
    func setResponsible(_ person: UUID, of scope: AccessScope) async throws {
        try await changingAccess {
            try await requireOnline().setResponsible(person, of: scope)
            await refresh()
        }
    }
    func setDisplayName(_ value: String) async throws {
        guard let me = myProfile else { throw AppError.message("Your profile is not loaded yet.") }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(text.count) else { throw AppError.message("Use a name between 1 and 80 characters.") }
        try await requireOnline().setDisplayName(text, of: me)
        await refreshAccount()
    }

    // MARK: Administration (admins only)

    func loadPeople() async throws {
        let remote = try requireOnline()
        let people = try await remote.profiles()
        try await storage?.change { $0.profiles = people }
    }
    func setActive(_ active: Bool, of profile: Profile) async throws {
        guard profile.user_id != userID || active else {
            throw AppError.message("You cannot deactivate your own account.")
        }
        try await requireOnline().setActive(active, of: profile)
        try await loadPeople()
    }
}
