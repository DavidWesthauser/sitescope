import Foundation

/// Sync: when it runs, what waits for upload and what failed.
extension AppViewModel {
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
        reloadImages()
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
        dismissNotices(nil)
    }
    func dismissNotice(_ notice: SyncNotice) {
        dismissNotices(notice.id)
    }
    private func dismissNotices(_ id: UUID?) {
        Task {
            do { try await requireLocal().dismissNotices(id) } catch { report(error) }
        }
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
    func refreshAccount() async {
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
}
