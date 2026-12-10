import SwiftUI

/// The app's view model: the state all screens show and the actions they trigger. It validates input and calls the
/// services. Screens read the phone's copy only (T-008), so everything is readable offline.
///
/// What works where, because only rooms have a `changes_count` counter to detect conflicts:
/// - offline and online: creating rooms, and inside a room its description, dimensions, status, image, scan and
///   drawings (queued and synced);
/// - online only: creating, renaming and deleting projects and houses, renaming and deleting rooms, project and
///   house images, sharing, the responsible person, comments.
/// Sign-in is required. The actions are grouped in the `AppViewModel+…` files.
@MainActor @Observable final class AppViewModel {
    private(set) var projects: [Project] = []
    private(set) var houses: [House] = []
    private(set) var rooms: [Room] = []
    /// The drawings of every room on the phone; screens filter by room.
    private(set) var annotations: [Drawing] = []
    private(set) var profiles: [Profile] = []
    private(set) var isAdmin = false
    private(set) var signedIn = false
    private(set) var isOnline = true
    private(set) var isSyncing = false
    /// Counts changes to who has access or is responsible, so screens that list people load them again.
    private(set) var accessVersion = 0
    private(set) var lastSync: Date?
    /// Why part of the server could not be read in the last sync, if anything.
    private(set) var syncProblem: String?
    private(set) var notices: [SyncNotice] = []
    private(set) var outbox: [OutboxItem] = []
    private(set) var levels: [String: Int] = [:]
    /// Raised when an image changes, so views reload it.
    private(set) var imageVersion = 0
    /// The images loaded for the screens, by path; nil entries are places without an image.
    private(set) var loadedImages: [String: Data] = [:]
    /// True while user actions run (`run`).
    private(set) var busy = false
    /// The message of the last failed action, shown in an alert until `dismissError`.
    private(set) var error: String?
    /// After a password reset link: the person is signed in and chooses a new password.
    private(set) var choosingNewPassword = false
    /// A notice after an email link, e.g. that the email is confirmed.
    private(set) var authNotice: String?

    // The services. Readable by the `AppViewModel+…` extensions; views only call the view model's methods.
    @ObservationIgnored private(set) var backend: SupabaseClient?
    @ObservationIgnored private(set) var remote: (any RemoteService)?
    @ObservationIgnored private(set) var local: LocalRepository?
    @ObservationIgnored private(set) var storage: LocalDataStore?
    @ObservationIgnored private(set) var engine: SyncService?
    @ObservationIgnored private(set) var images: ImageStoring?
    private let connectivity: ConnectivityMonitor
    /// Where account folders live; tests pass their own.
    private let dataRoot: URL?

    /// The server the view model talks to.
    @MainActor struct Server {
        /// Sign-in; nil means nobody can sign in.
        var backend: SupabaseClient?
        var remote: (any RemoteService)?

        /// The project from `Secrets.xcconfig`; throws with the reason when it is missing.
        static func configured() throws -> Server {
            let backend = SupabaseClient(config: try .load())
            return Server(backend: backend, remote: SupabaseService(backend: backend))
        }
    }

    /// `server` defaults to the configured project, `connectivity` to the phone's network state.
    init(dataRoot: URL? = nil, server: Server? = nil, connectivity: ConnectivityMonitor? = nil) {
        self.dataRoot = dataRoot
        self.connectivity = connectivity ?? ConnectivityMonitor()
        do {
            let server = try server ?? .configured()
            backend = server.backend
            remote = server.remote
            if let user = backend?.user { openAccount(user.id) }
        } catch {
            report(error)
        }
        self.connectivity.onChange = { [weak self] online in
            self?.isOnline = online
            if online { self?.syncSoon() }
        }
        self.connectivity.start()
    }
    /// For tests and previews: signed in on a local file, without sign-in. With `remote` (a fake server in tests)
    /// the file syncs with it.
    init(offlineFileURL: URL, remote: (any RemoteService)? = nil) {
        dataRoot = nil
        connectivity = ConnectivityMonitor()
        self.remote = remote
        do {
            open(try LocalDataStore(fileURL: offlineFileURL))
        } catch {
            report(error)
        }
        if remote != nil { startSync() }
    }

    /// Opens the phone's storage of one account and starts syncing it.
    private func openAccount(_ user: UUID) {
        do {
            open(try LocalDataStore(fileURL: LocalDataStore.accountFile(for: user, in: dataRoot)))
        } catch {
            report("This iPhone’s copy could not be opened: \(error.localizedDescription)")
        }
        startSync()
    }
    private func open(_ storage: LocalDataStore) {
        self.storage = storage
        let local = LocalRepository(storage: storage)
        local.changed = { [weak self] in self?.syncSoon() }
        self.local = local
        storage.onChange = { [weak self] data in self?.show(data) }
        show(storage.data)
        // Images are remembered per account: another account's "already downloaded" must not hide this one's.
        images = ImageService(storage: storage, files: remote)
        clearLoadedImages()
        signedIn = true
    }
    private func startSync() {
        if let storage, let remote {
            let engine = SyncService(storage: storage, remote: remote)
            engine.onStateChange = { [weak self] in self?.showSyncState() }
            self.engine = engine
            local?.fetchAsset = { [weak remote] path in
                guard let remote else { throw AppError.message("Not signed in.") }
                return try await remote.download(path: path)
            }
        }
        syncSoon()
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

    // MARK: Actions and errors

    /// Actions waiting for the one that is running.
    @ObservationIgnored private var queuedOperations: [@MainActor () async throws -> Void] = []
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
                do { try await next() } catch { report(error) }
            }
        }
    }
    /// Shows an error to the user.
    func report(_ error: Error) { self.error = error.localizedDescription }
    /// Shows a message (English, translated when shown) as an error to the user.
    func report(_ message: String) { error = message }
    func dismissError() { error = nil }

    func requireLocal() throws -> LocalRepository {
        guard let local else { throw AppError.message("Please sign in.") }
        return local
    }
    /// The server for online-only actions; offline they explain why they can't run.
    func requireOnline() throws -> any RemoteService {
        guard let remote else { throw AppError.message("Sign-in isn’t available in this build.") }
        guard isOnline else { throw AppError.message("You’re offline. This needs a connection.") }
        return remote
    }

    // MARK: Account

    /// Returns false when the account was created but still needs email confirmation.
    func signIn(email: String, password: String, register: Bool) async throws -> Bool {
        let backend = try requireBackend()
        let active: Bool
        do {
            active = try await backend.authenticate(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password, register: register)
        } catch let failure as HTTPFailure {
            throw AppError.message(Self.signInMessage(failure))
        } catch  where SyncService.isOffline(error) {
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
    private func requireBackend() throws -> SupabaseClient {
        guard let backend else { throw AppError.message("Sign-in isn’t available in this build.") }
        return backend
    }

    /// Handles a link from a Supabase email that opened the app: signs in (confirmed email) or signs in and asks for
    /// a new password (reset). Expired or used links say so.
    func handleAuthLink(_ url: URL) async {
        guard let result = AuthLink.parse(url) else { return }
        switch result {
        case .failure(.expired):
            report("This link has expired or was already used. Request a new one from the sign-in screen.")
        case .failure(.other(let message)):
            report(message)
        case .success(let link):
            do {
                let backend = try requireBackend()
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
                report(error)
            }
        }
    }
    /// Sets the new password chosen after a reset link.
    func setNewPassword(_ password: String) async throws {
        let backend = try requireBackend()
        guard password.count >= 6 else { throw AppError.message("Use at least 6 characters.") }
        do {
            try await backend.updatePassword(password)
        } catch let failure as HTTPFailure
            where failure.message.localizedCaseInsensitiveContains("different from the old")
        {
            throw AppError.message("This is already your password. Choose a different one.")
        }
        choosingNewPassword = false
        authNotice = "Your new password is saved."
    }
    /// Closes the new-password sheet without a new password; the old one stays.
    func cancelNewPassword() { choosingNewPassword = false }
    func dismissAuthNotice() { authNotice = nil }
    func requestPasswordReset(email: String) async throws {
        let backend = try requireBackend()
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
        images = nil
        show(LocalData())
        clearLoadedImages()
        signedIn = false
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
        guard let path = imagePath(of: scope), let images else { return }
        loadedImages[path] = await images.image(at: path, online: isOnline)
    }
    /// Sets the image from JPEG data (the view scales it first). Rooms: works offline and uploads with the room.
    /// Projects and houses: online only, replacing the previous image.
    func setImage(_ jpeg: Data, of scope: AccessScope) async throws {
        guard let path = imagePath(of: scope) else { return }
        switch scope {
        case .room(_, _, let room):
            try await requireLocal().setRoomImage(room, data: jpeg)
        case .project, .house:
            _ = try requireOnline()
            try await requireImages().replace(at: path, with: jpeg)
        }
        loadedImages[path] = jpeg
        imageVersion += 1
    }
    /// Removes the image of a project, house or room. Online only: deleting a file in the storage-bucket needs the
    /// responsible person (level 3), also for room images.
    func removeImage(of scope: AccessScope) async throws {
        _ = try requireOnline()
        guard let path = imagePath(of: scope) else { return }
        try await requireImages().remove(at: path)
        loadedImages[path] = nil
        imageVersion += 1
    }
    /// After a refresh images are downloaded again.
    func reloadImages() {
        images?.downloadAgain()
        clearLoadedImages()
    }
    private func clearLoadedImages() {
        loadedImages.removeAll()
        imageVersion += 1
    }
    private func requireImages() throws -> ImageStoring {
        guard let images else { throw AppError.message("Please sign in.") }
        return images
    }

    // MARK: Rights (from the phone's cache; the server decides when changes upload)

    /// The caller's level on a scope. A room created on this phone that has not reached the server yet belongs to
    /// its creator, who is responsible for it.
    func level(on scope: AccessScope) -> AccessLevel {
        if let value = levels[scope.cacheKey] { return AccessLevel(serverValue: value) }
        if case .room(_, _, let room) = scope, storage?.data.isOnServer(room.id) == false { return .responsible }
        return .none
    }
    /// Runs a change of who has access or is responsible, then tells screens that list people to load them again.
    func changingAccess(_ change: () async throws -> Void) async rethrows {
        defer { accessVersion += 1 }
        try await change()
    }
}
