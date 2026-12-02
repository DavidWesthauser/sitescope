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
        case .synced: return "Up to date"
        case .waiting: return "Waiting to upload"
        case .failed(let reason): return "Upload failed: \(reason)"
        }
    }
}

/// The sync state in the bottom toolbar, only while there is something to say: syncing, or not syncing (offline or
/// refused changes). Nothing when all is well; there is no "last updated" time.
struct SyncStatusView: View {
    @EnvironmentObject var store: Store

    /// Whether the line has anything to show.
    static func isVisible(_ store: Store) -> Bool {
        store.isSyncing || !store.isOnline || store.failedChanges > 0
    }

    var body: some View {
        Group {
            if store.isSyncing {
                Text("Syncing…").font(.caption)
            } else if !store.isOnline {
                Text("Can’t sync – offline. Changes are saved on this iPhone.").font(.caption)
                    .foregroundStyle(Color("Warning"))
            } else if store.failedChanges > 0 {
                // The status itself is the way to try again, where people look when something is wrong.
                Button {
                    Task { await store.syncNow() }
                } label: {
                    Text(
                        store.failedChanges == 1
                            ? "1 change couldn’t upload · Retry"
                            : "\(store.failedChanges) changes couldn’t upload · Retry"
                    )
                    .font(.caption)
                }
                .tint(Color("Warning"))
                .accessibilityHint("Tries the changes that couldn’t upload again.")
            }
        }
        .accessibilityIdentifier("sync.status")
    }
}

/// Puts `SyncStatusView` in the bottom toolbar while it has something to show, with room under the last row so
/// the floating bar never covers it.
private struct SyncStatusBar: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        let visible = SyncStatusView.isVisible(store)
        content
            .toolbar {
                if visible { ToolbarItem(placement: .status) { SyncStatusView() } }
            }
            .contentMargins(.bottom, visible ? 56 : 0, for: .scrollContent)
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
                        .swipeActions { Button("Dismiss") { store.dismissNotice(notice) } }
                }
            } header: {
                Text("Resolved while syncing")
            } footer: {
                Text("Swipe to dismiss.")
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
    /// The sync status in the bottom toolbar, shown only while syncing or when something can't sync.
    func syncStatusBar() -> some View { modifier(SyncStatusBar()) }

    /// Swipe to retry a change the server refused.
    func retrySwipe(_ key: RecordKey, store: Store) -> some View {
        swipeActions(edge: .leading) {
            if case .failed = store.syncState(of: key) {
                Button("Retry", systemImage: "arrow.clockwise") { Task { await store.retry(key) } }.tint(.accentColor)
            }
        }
    }
}
