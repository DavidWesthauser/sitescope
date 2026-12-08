import SwiftUI

/// A record's way to the server: nothing when it is there, a cloud with an arrow while it waits, a warning when the
/// server refused it.
struct SyncBadge: View {
    let state: ItemSyncState
    var body: some View {
        switch state {
        case .synced:
            EmptyView()
        case .waiting:
            EmptyView()
        case .failed:
            Image(systemName: "exclamationmark.icloud").foregroundStyle(Color("Warning"))
                .accessibilityLabel(Self.text(for: state))
        }
    }
    static func text(for state: ItemSyncState) -> String {
        switch state {
        case .synced: return "Up to date".localized
        case .waiting: return "Waiting to upload".localized
        case .failed(let reason): return String(format: "Upload failed: %@".localized, reason.localized)
        }
    }
}

/// The sync state for the Sync section in Settings, only while there is something to say.
struct SyncStatusText: View {
    @EnvironmentObject var store: Store

    /// Whether the line has anything to show.
    static func isVisible(_ store: Store) -> Bool {
        store.isSyncing || !store.isOnline || store.failedChanges > 0
    }

    var body: some View {
        Group {
            if store.isSyncing {
                Text("Syncing…")
            } else if !store.isOnline {
                Text("Offline")
            } else if store.failedChanges > 0 {
                Text(counted(store.failedChanges, "change") + " not uploaded")
            }
        }
        .accessibilityIdentifier("sync.status")
    }
}

/// What can't sync on this screen, as rows in the list instead of a banner over it, and only while there is a
/// problem. It names what failed and says what happens next (HIG Feedback). Offline, everything waits on the phone;
/// online, rooms the server refused are listed by name with a Retry button.
struct SyncStatusSection: View {
    @EnvironmentObject var store: Store
    /// The rooms this screen is about; nil for all of them.
    var rooms: Set<UUID>?

    private var failed: [(key: RecordKey, name: String, reason: String)] {
        store.failedItems.filter { rooms?.contains($0.key.id) ?? true }
    }
    private var waiting: Int {
        store.outbox.filter { $0.lastError == nil && (rooms?.contains($0.key.id) ?? true) }.count
    }

    var body: some View {
        if !store.isOnline || !failed.isEmpty {
            Section {
                if !store.isOnline {
                    Label {
                        Text(waiting > 0 ? counted(waiting, "change") + " waiting to upload" : "You’re offline")
                    } icon: {
                        Image(systemName: "icloud.slash").foregroundStyle(.secondary)
                    }
                }
                ForEach(failed, id: \.key) { item in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("“\(item.name)” not uploaded")
                            Text(item.reason).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.icloud").foregroundStyle(Color("Warning"))
                    }
                    .accessibilityElement(children: .combine)
                }
                if !failed.isEmpty {
                    Button("Retry Upload", systemImage: "arrow.clockwise") {
                        Task { for item in failed { await store.retry(item.key) } }
                    }
                    .disabled(!store.isOnline || store.isSyncing)
                    .accessibilityIdentifier("sync.retry")
                }
            } header: {
                Text("Sync")
            } footer: {
                Text(
                    store.isOnline
                        ? "Your changes are saved on this iPhone and are not lost."
                        : "Changes are saved on this iPhone and upload when you’re back online.")
            }
            .accessibilityIdentifier("sync.status")
        }
    }
}

/// What sync resolved on the user's behalf (T-008: no change is dropped silently), until they dismiss it.
struct SyncNoticesSection: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if !store.notices.isEmpty {
            Section {
                ForEach(store.notices) { notice in
                    Label(notice.text, systemImage: "arrow.triangle.merge")
                        .swipeActions { Button("Dismiss", role: .destructive) { store.dismissNotice(notice) } }
                }
            } header: {
                HStack {
                    Text("Resolved while syncing")
                    Spacer()
                    Button("Clear") { store.dismissAllNotices() }
                        .font(.subheadline)
                        .textCase(nil)
                        .accessibilityIdentifier("notices.clear")
                }
            } footer: {
                Text("Swipe a note to dismiss it, or clear them all.")
            }
        }
    }
}

/// "Retry Upload" for context menus of rows the server refused.
struct RetryMenuButton: View {
    @EnvironmentObject var store: Store
    let key: RecordKey
    var body: some View {
        if case .failed = store.syncState(of: key) {
            Button("Retry Upload", systemImage: "arrow.clockwise") { Task { await store.retry(key) } }
        }
    }
}

extension View {
    /// Swipe to retry a change the server refused.
    func retrySwipe(_ key: RecordKey, store: Store) -> some View {
        swipeActions(edge: .leading) {
            if case .failed = store.syncState(of: key) {
                Button("Retry", systemImage: "arrow.clockwise") { Task { await store.retry(key) } }.tint(.accentColor)
            }
        }
    }
}
