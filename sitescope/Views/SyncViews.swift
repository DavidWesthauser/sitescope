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
    @Environment(AppViewModel.self) var appModel

    /// Whether the line has anything to show.
    static func isVisible(_ appModel: AppViewModel) -> Bool {
        appModel.isSyncing || !appModel.isOnline || appModel.failedChanges > 0
    }

    var body: some View {
        Group {
            if appModel.isSyncing {
                Text("Syncing…")
            } else if !appModel.isOnline {
                Text("Offline")
            } else if appModel.failedChanges > 0 {
                Text(counted(appModel.failedChanges, "change") + " not uploaded")
            }
        }
        .accessibilityIdentifier("sync.status")
    }
}

/// What can't sync on this screen, as rows in the list instead of a banner over it, and only while there is a
/// problem. It names what failed and says what happens next (HIG Feedback). Offline, everything waits on the phone;
/// online, rooms the server refused are listed by name with a Retry button.
struct SyncStatusSection: View {
    @Environment(AppViewModel.self) var appModel
    /// The rooms this screen is about; nil for all of them.
    var rooms: Set<UUID>?

    private var failed: [(key: RecordKey, name: String, reason: String)] {
        appModel.failedItems.filter { rooms?.contains($0.key.id) ?? true }
    }
    private var waiting: Int {
        appModel.outbox.filter { $0.lastError == nil && (rooms?.contains($0.key.id) ?? true) }.count
    }

    var body: some View {
        if !appModel.isOnline || !failed.isEmpty {
            Section {
                if !appModel.isOnline {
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
                        Task { for item in failed { await appModel.retry(item.key) } }
                    }
                    .disabled(!appModel.isOnline || appModel.isSyncing)
                    .accessibilityIdentifier("sync.retry")
                }
            } header: {
                Text("Sync")
            } footer: {
                Text(
                    appModel.isOnline
                        ? "Your changes are saved on this iPhone and are not lost."
                        : "Changes are saved on this iPhone and upload when you’re back online.")
            }
            .accessibilityIdentifier("sync.status")
        }
    }
}

/// What sync resolved on the user's behalf (T-008: no change is dropped silently), until they dismiss it.
struct SyncNoticesSection: View {
    @Environment(AppViewModel.self) var appModel
    var body: some View {
        if !appModel.notices.isEmpty {
            Section {
                ForEach(appModel.notices) { notice in
                    Label(notice.text, systemImage: "arrow.triangle.merge")
                        .swipeActions { Button("Dismiss", role: .destructive) { appModel.dismissNotice(notice) } }
                }
            } header: {
                HStack {
                    Text("Resolved while syncing")
                    Spacer()
                    Button("Clear") { appModel.dismissAllNotices() }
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
    @Environment(AppViewModel.self) var appModel
    let key: RecordKey
    var body: some View {
        if case .failed = appModel.syncState(of: key) {
            Button("Retry Upload", systemImage: "arrow.clockwise") { Task { await appModel.retry(key) } }
        }
    }
}

extension View {
    /// Swipe to retry a change the server refused.
    func retrySwipe(_ key: RecordKey, appModel: AppViewModel) -> some View {
        swipeActions(edge: .leading) {
            if case .failed = appModel.syncState(of: key) {
                Button("Retry", systemImage: "arrow.clockwise") { Task { await appModel.retry(key) } }.tint(
                    .accentColor)
            }
        }
    }
}
