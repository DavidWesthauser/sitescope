import SwiftUI

/// The app's view model: the state all screens show and the actions they trigger. It validates input and calls the
/// services. Screens read the phone's copy only (T-008), so everything is readable offline.
///
/// What works where, because only rooms have a `changes_count` counter to detect conflicts:
/// - offline and online: creating rooms, and inside a room its description, dimensions, status, image, scan and
///   drawings (queued and synced);
/// - online only: creating, renaming and deleting projects and houses, renaming and deleting rooms, project and
///   house images, sharing, the responsible person, comments.
/// Sign-in is required.
@MainActor final class Store: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published private(set) var houses: [House] = []
    @Published private(set) var rooms: [Room] = []
    /// The drawings of every room on the phone; screens filter by room.
    @Published private(set) var annotations: [Annotation] = []
    @Published private(set) var profiles: [Profile] = []
    @Published private(set) var isAdmin = false
    @Published private(set) var signedIn = false
    @Published private(set) var isOnline = true
    @Published private(set) var isSyncing = false
    /// Counts changes to who has access or is responsible, so screens that list people load them again.
    @Published private(set) var accessVersion = 0
    @Published private(set) var lastSync: Date?
    /// Why part of the server could not be read in the last sync, if anything.
    @Published private(set) var syncProblem: String?
    @Published private(set) var notices: [SyncNotice] = []
    @Published private(set) var outbox: [OutboxItem] = []
    @Published private(set) var levels: [String: Int] = [:]
    /// Raised when an image changes, so views reload it.
    @Published private(set) var imageVersion = 0
    @Published var busy = false
    @Published var error: String?

    private var backend: Backend?
    private var remote: RemoteStore?
    private var local: LocalRepository?
    private var storage: LocalDataStore?
    private var engine: SyncEngine?
    private let connectivity = Connectivity()
    /// Where account folders live; tests pass their own.
    private let dataRoot: URL?
    /// Fixed-name images (projects, houses) downloaded fresh in this session; a refresh downloads them again.
    private var freshImages = Set<String>()
    /// The images loaded for the screens, by path; nil entries are places without an image.
    @Published private(set) var loadedImages: [String: Data] = [:]

    init(dataRoot: URL? = nil) {
        self.dataRoot = dataRoot
        do {
            let backend = Backend(config: try .load())
            self.backend = backend
            remote = RemoteStore(backend: backend)
            if let user = backend.user { openAccount(user.id) }
        } catch {
            self.error = error.localizedDescription
        }
        connectivity.onChange = { [weak self] online in
            self?.isOnline = online
            if online { self?.syncSoon() }
        }
        connectivity.start()
    }
    /// For tests and previews: signed in on a local file, without a server.
    init(offlineFileURL: URL) {
        dataRoot = nil
        open(try? LocalDataStore(fileURL: offlineFileURL))
    }

    /// Opens the phone's storage of one account and starts syncing it.
    private func openAccount(_ user: UUID) {
        do {
            open(try LocalDataStore(fileURL: LocalDataStore.accountFile(for: user, in: dataRoot)))
        } catch {
            self.error = "This iPhone’s copy could not be opened: \(error.localizedDescription)"
        }
        if let storage, let remote {
            let engine = SyncEngine(storage: storage, remote: remote)
            engine.onStateChange = { [weak self] in self?.showSyncState() }
            self.engine = engine
            local?.fetchAsset = { [weak remote] path in
                guard let remote else { throw AppError.message("Not signed in.") }
                return try await remote.download(path: path)
            }
        }
        syncSoon()
    }
    private func open(_ storage: LocalDataStore?) {
        guard let storage else { return }
        self.storage = storage
        let local = LocalRepository(storage: storage)
        local.changed = { [weak self] in self?.syncSoon() }
        self.local = local
        storage.onChange = { [weak self] data in self?.show(data) }
        show(storage.data)
        // Images are remembered per account: another account's "already downloaded" must not hide this one's.
        freshImages.removeAll()
        loadedImages.removeAll()
        imageVersion += 1
        signedIn = true
    }
    private func show(_ data: LocalData) {
        func sorted<T>(_ list: [T], _ name: (T) -> String) -> [T] {
            list.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        }
        projects = sorted(data.projects, \.name)
        houses = sorted(data.houses, \.name)
        rooms = sorted(data.rooms, \.name)
        annotations = data.drawings
        profiles = data.profiles
        isAdmin = data.isAdmin
        notices = data.notices
        outbox = data.outbox
        levels = data.levels
        lastSync = data.lastSync
    }
    private func showSyncState() {
        isSyncing = engine?.isSyncing ?? false
        syncProblem = engine?.problem
        if engine?.isOffline == true { isOnline = false } else if connectivity.isOnline { isOnline = true }
    }

    var hasBackend: Bool { backend != nil }
    var accountEmail: String? { backend?.user?.email }
    var userID: UUID? { backend?.user?.id }
    var myProfile: Profile? { profiles.first { $0.user_id == userID } }
    func name(of person: UUID?) -> String {
        guard let person else { return "Nobody" }
        return profiles.first { $0.user_id == person }?.display_name ?? "Unknown person"
    }
    /// A person as the signed-in user reads it on screen: "You" for themselves, else their name.
    func shownName(of person: UUID?) -> String {
        person != nil && person == userID ? "You" : name(of: person)
    }

    /// Actions waiting for the one that is running.
    private var queuedOperations: [@MainActor () async throws -> Void] = []
    /// Runs user actions one at a time, in order. An action started while another runs waits for it instead of
    /// being dropped. `busy` stays true until the queue is empty; a failing action reports its error and the next
    /// one still runs.
    func run(_ operation: @escaping @MainActor () async throws -> Void) {
        queuedOperations.append(operation)
        guard !busy else { return }
        busy = true
        Task {
            // Main actor: nothing can enqueue between the last check of the loop and resetting `busy`.
            defer { busy = false }
            while !queuedOperations.isEmpty {
                let next = queuedOperations.removeFirst()
                do { try await next() } catch { self.error = error.localizedDescription }
            }
        }
    }
    /// The storage for the AR screen, which hands it to its own view model.
    func requireRepository() throws -> DataRepository {
        guard let local else { throw AppError.message("Please sign in.") }
        return local
    }
    private func requireLocal() throws -> LocalRepository {
        guard let local else { throw AppError.message("Please sign in.") }
        return local
    }
    /// The server for online-only actions; offline they explain why they can't run.
    private func requireOnline() throws -> RemoteStore {
        guard let remote else { throw AppError.message("Sign-in isn’t available in this build.") }
        guard isOnline else { throw AppError.message("You’re offline. This needs a connection.") }
        return remote
    }

    // MARK: Account

    /// Returns false when the account was created but still needs email confirmation.
    func signIn(email: String, password: String, register: Bool) async throws -> Bool {
        guard let backend else { throw AppError.message("Sign-in isn’t available in this build.") }
        let active: Bool
        do {
            active = try await backend.authenticate(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password, register: register)
        } catch let failure as HTTPFailure {
            throw AppError.message(Self.signInMessage(failure))
        } catch  where SyncEngine.isOffline(error) {
            throw AppError.message("You’re offline. Connect to the internet to sign in.")
        }
        if active, let user = backend.user { openAccount(user.id) }
        return active
    }
    /// Plain sentences for the usual sign-in problems instead of the server's codes.
    private static func signInMessage(_ failure: HTTPFailure) -> String {
        let text = failure.message.lowercased()
        if text.contains("invalid login") { return "The email or password is wrong." }
        if text.contains("not confirmed") { return "Confirm your email first. Check your inbox for the link." }
        if text.contains("already registered") {
            return "There is already an account with this email. Sign in instead."
        }
        return failure.message
    }
    /// After a password reset link: the person is signed in and chooses a new password.
    @Published var choosingNewPassword = false
    /// A notice after an email link, e.g. that the email is confirmed.
    @Published var authNotice: String?

    /// Handles a link from a Supabase email that opened the app: signs in (confirmed email) or signs in and asks for
    /// a new password (reset). Expired or used links say so.
    func handleAuthLink(_ url: URL) async {
        guard let result = AuthLink.parse(url) else { return }
        guard let backend else {
            error = "Sign-in isn’t available in this build."
            return
        }
        switch result {
        case .failure(.expired):
            error = "This link has expired or was already used. Request a new one from the sign-in screen."
        case .failure(.other(let message)):
            error = message
        case .success(let link):
            do {
                if signedIn { await signOut() }
                try await backend.adopt(link)
                guard let user = backend.user else { return }
                openAccount(user.id)
                await refreshAccount()
                if link.kind == .recovery {
                    choosingNewPassword = true
                } else {
                    authNotice = "Your email is confirmed. You’re signed in."
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
    /// Sets the new password chosen after a reset link.
    func setNewPassword(_ password: String) async throws {
        guard let backend else { throw AppError.message("Sign-in isn’t available in this build.") }
        guard password.count >= 6 else { throw AppError.message("Use at least 6 characters.") }
        try await backend.updatePassword(password)
        choosingNewPassword = false
        authNotice = "Your new password is saved."
    }
    func requestPasswordReset(email: String) async throws {
        guard let backend else { throw AppError.message("Sign-in isn’t available in this build.") }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@") else { throw AppError.message("Enter your email first.") }
        try await backend.requestPasswordReset(email: address)
    }
    /// Signs out. The account's copy and its waiting changes stay on the phone for the next sign-in.
    func signOut() async {
        await backend?.signOut()
        storage?.onChange = nil
        storage = nil
        local = nil
        engine = nil
        show(LocalData())
        freshImages.removeAll()
        loadedImages.removeAll()
        imageVersion += 1
        signedIn = false
    }

    // MARK: Sync

    /// Starts a sync in the background; changes made meanwhile are picked up by a follow-up pass.
    func syncSoon() {
        guard let engine else { return }
        Task {
            await engine.sync()
            await refreshAccount()
        }
    }
    /// Pull to refresh: waits for the sync, so the spinner shows how long it takes.
    func refresh() async {
        await engine?.sync()
        await refreshAccount()
        freshImages.removeAll()
        loadedImages.removeAll()
        imageVersion += 1
    }
    /// "Sync Now" in Settings: something the user asks for, so failed changes are tried again too.
    func syncNow() async {
        await engine?.retry()
        await refreshAccount()
    }
    func retry(_ key: RecordKey? = nil) async {
        await engine?.retry(key?.id)
    }
    func dismissAllNotices() {
        Task { try? await storage?.change { $0.notices.removeAll() } }
    }
    func dismissNotice(_ notice: SyncNotice) {
        Task { try? await storage?.change { $0.notices.removeAll { $0.id == notice.id } } }
    }
    /// Only rooms wait for upload; projects and houses are always what the server last said.
    func syncState(of key: RecordKey) -> ItemSyncState {
        guard key.entity == .room, let item = outbox.first(where: { $0.key == key }) else { return .synced }
        return item.lastError.map(ItemSyncState.failed) ?? .waiting
    }
    /// Rooms the server refused, with their name and the reason.
    var failedItems: [(key: RecordKey, name: String, reason: String)] {
        outbox.compactMap { item in
            guard let reason = item.lastError else { return nil }
            return (item.key, storage?.data.name(of: item.key) ?? "Room", reason)
        }
    }
    var waitingChanges: Int { outbox.count }
    /// Waiting and not refused, so Settings does not count failed changes twice.
    var pendingChanges: Int { outbox.filter { $0.lastError == nil }.count }
    var failedChanges: Int { outbox.filter { $0.lastError != nil }.count }

    /// Names, admin state and the level on every scope, cached so they work offline.
    private func refreshAccount() async {
        guard let remote, isOnline, let storage else { return }
        do {
            let people = try await remote.profiles()
            let admin = try await remote.isAdmin()
            var levels: [String: Int] = [:]
            for scope in allScopes() { levels[scope.cacheKey] = try await remote.level(on: scope).rawValue }
            let found = levels
            try await storage.change { data in
                data.profiles = people
                data.isAdmin = admin
                data.levels.merge(found) { _, new in new }
            }
        } catch {
            // Rights stay as last known; the next sync tries again.
        }
    }
    private func allScopes() -> [AccessScope] {
        var scopes = projects.map(AccessScope.project)
        for house in houses {
            guard let project = projects.first(where: { $0.id == house.project_id }) else { continue }
            scopes.append(.house(project, house))
        }
        for room in rooms where storage?.data.isOnServer(room.id) == true {
            guard let project = projects.first(where: { $0.id == room.project_id }),
                let house = houses.first(where: { $0.id == room.house_id })
            else { continue }
            scopes.append(.room(project, house, room))
        }
        return scopes
    }

    // MARK: Rights (from the phone's cache; the server decides when changes upload)

    /// The caller's level on a scope. A room created on this phone that has not reached the server yet belongs to
    /// its creator, who is responsible for it.
    func level(on scope: AccessScope) -> AccessLevel {
        if let value = levels[scope.cacheKey] { return AccessLevel(serverValue: value) }
        if case .room(_, _, let room) = scope, storage?.data.isOnServer(room.id) == false { return .responsible }
        return .none
    }
    private func own(_ scope: AccessScope) async throws {
        try await storage?.change { $0.levels[scope.cacheKey] = AccessLevel.responsible.rawValue }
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
    /// The description to store, or an error when it is too long.
    private static func description(_ value: String) throws -> String? {
        guard let text = DescriptionText.normalized(value) else {
            throw AppError.message("Use at most \(DescriptionText.maximumLength) characters.")
        }
        return text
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

    // MARK: Images

    /// Where a scope's image is: one fixed name per project, house and room.
    private func imagePath(of scope: AccessScope) -> String? {
        switch scope {
        case .project(let project): return StoragePaths.projectImage(project.id)
        case .house(let project, let house): return StoragePaths.houseImage(house.id, in: project.id)
        case .room(_, _, let room): return StoragePaths.roomImage(room)
        }
    }
    /// The loaded image of a scope (see `loadImage`), or nil while there is none or it isn't loaded yet.
    func image(of scope: AccessScope) -> Data? { imagePath(of: scope).flatMap { loadedImages[$0] } }
    /// Loads a scope's image for its screen. The screen calls this, not the image row: the row only exists once
    /// there is an image (or in edit mode), so it could never start the load itself.
    func loadImage(of scope: AccessScope) async {
        guard let path = imagePath(of: scope) else { return }
        loadedImages[path] = await imageData(of: scope)
    }
    /// The image of a project, house or room as JPEG data, or nil if there is none. Images keep one name, so they
    /// are downloaded fresh once per session (and after a refresh) and the phone's copy is used offline. A room
    /// image set on this phone and not uploaded yet is always the phone's copy.
    func imageData(of scope: AccessScope) async -> Data? {
        guard let path = imagePath(of: scope), let storage else { return nil }
        let waiting = storage.data.pendingAssets.contains(path)
        if isOnline, !waiting, !freshImages.contains(path), let remote {
            freshImages.insert(path)
            if let data = try? await remote.download(path: path) {
                try? storage.writeAsset(path: path, data: data)
                return data
            }
        }
        return storage.hasAsset(path) ? try? storage.readAsset(path: path) : nil
    }
    /// Sets the image from JPEG data (the view scales it first). Rooms: works offline and uploads with the room.
    /// Projects and houses: online only, replacing the previous image.
    func setImage(_ jpeg: Data, of scope: AccessScope) async throws {
        switch scope {
        case .room(_, _, let room):
            try await requireLocal().setRoomImage(room, data: jpeg)
        case .project, .house:
            let remote = try requireOnline()
            guard let path = imagePath(of: scope) else { return }
            do {
                try await remote.upload(path: path, data: jpeg, type: "image/jpeg", overwrite: true)
            } catch let failure as HTTPFailure where SyncEngine.readable(failure) != failure.message {
                throw AppError.message("Images can’t be stored online yet.")
            }
            try storage?.writeAsset(path: path, data: jpeg)
            freshImages.insert(path)
        }
        if let path = imagePath(of: scope) { loadedImages[path] = jpeg }
        imageVersion += 1
    }

    /// Removes the image of a project, house or room. Online only: deleting a file in the storage-bucket needs the
    /// responsible person (level 3), also for room images.
    func removeImage(of scope: AccessScope) async throws {
        let remote = try requireOnline()
        guard let path = imagePath(of: scope), let storage else { return }
        try await remote.deleteFile(path: path)
        try storage.removeAsset(path: path)
        try await storage.change { $0.pendingAssets.removeAll { $0 == path } }
        freshImages.insert(path)
        loadedImages[path] = nil
        imageVersion += 1
    }

    // MARK: Comments (online only)

    func commentCount(on scope: AccessScope) async throws -> Int {
        try await requireOnline().commentCount(on: scope)
    }
    func comments(on scope: AccessScope) async throws -> [Comment] {
        try await requireOnline().comments(on: scope)
    }
    /// Posts text, a photo (JPEG) and/or a voice message (M4A). The files go to the bucket first, named after the
    /// comment; if the comment can't be saved, they are removed again.
    func addComment(
        _ text: String, photo: Data? = nil, voice: Data? = nil, on scope: AccessScope,
        replyingTo parent: Comment? = nil
    ) async throws {
        let hasAttachment = photo != nil || voice != nil
        guard CommentRules.canPost(text, hasAttachment: hasAttachment) else {
            throw AppError.message("Write between 1 and \(CommentRules.maximumLength) characters.")
        }
        let remote = try requireOnline()
        let id = UUID()
        var uploaded: [String] = []
        do {
            var paths: [CommentAttachment: String] = [:]
            for (kind, data) in [(CommentAttachment.photo, photo), (.voice, voice)] {
                guard let data else { continue }
                let path = StoragePaths.commentFile(scope, comment: id, kind: kind)
                try await remote.upload(path: path, data: data, type: kind.contentType, overwrite: false)
                uploaded.append(path)
                paths[kind] = path
            }
            try await remote.addComment(
                id: id, body: CommentRules.normalized(text), imagePath: paths[.photo], audioPath: paths[.voice],
                on: scope, replyingTo: parent?.id)
        } catch {
            for path in uploaded { try? await remote.deleteFile(path: path) }
            throw error
        }
    }
    /// Removes the comment's files first: once the row is gone, only the responsible person could delete them.
    func deleteComment(_ comment: Comment) async throws {
        let remote = try requireOnline()
        for path in [comment.image_path, comment.audio_path].compactMap({ $0 }) {
            try? await remote.deleteFile(path: path)
        }
        try await remote.deleteComment(comment.id)
    }
    /// A comment's photo or voice message, or nil if it is gone.
    func commentFile(_ path: String) async throws -> Data? {
        try await requireOnline().download(path: path)
    }
    func setCommentHidden(_ comment: Comment, hidden: Bool) async throws {
        try await requireOnline().setCommentHidden(comment.id, hidden: hidden)
    }

    // MARK: Sharing and responsibility (online only)

    func grants(on scope: AccessScope) async throws -> [AccessGrant] {
        try await requireOnline().grants(on: scope)
    }
    func grant(_ role: AccessRole, on scope: AccessScope, toEmail email: String) async throws {
        defer { accessVersion += 1 }
        try await requireOnline().grant(role, on: scope, toEmail: email)
    }
    func revoke(_ grant: AccessGrant) async throws {
        defer { accessVersion += 1 }
        try await requireOnline().revoke(grant)
    }
    /// Changes the role of someone who already has access here. `grant_access` adds or replaces a grant by email
    /// and the app cannot see other people's emails, so the caller confirms the person's email. If it belongs to
    /// someone else, whatever the call added or changed for that account is undone and nothing changes.
    func changeRole(
        of existing: AccessGrant, to role: AccessRole, on scope: AccessScope, confirmingEmail email: String
    ) async throws {
        defer { accessVersion += 1 }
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
        defer { accessVersion += 1 }
        try await requireOnline().setResponsible(person, of: scope)
        await refresh()
    }
    func setDisplayName(_ value: String) async throws {
        guard let me = myProfile else { throw AppError.message("Your profile is not loaded yet.") }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(text.count) else { throw AppError.message("Use a name between 1 and 80 characters.") }
        try await requireOnline().setDisplayName(text, of: me)
        await refreshAccount()
    }

    // MARK: Administration (admins only, online only)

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
