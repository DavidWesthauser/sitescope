import SwiftUI

/// The comments of one project, house or room, as the `comments` table defines them: anyone who can see the place
/// writes and replies; authors delete their own, the responsible person any; admins hide and show them again.
/// Online only, like everything that isn't inside a room. Images and voice messages are listed but can't be added
/// yet (they need the storage-bucket).
struct CommentsView: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    @State private var comments: [Comment] = []
    @State private var loaded = false
    @State private var loadError: String?
    @State private var draft = ""
    @State private var replyingTo: Comment?
    @State private var deleting: Comment?
    @FocusState private var writing: Bool

    var body: some View {
        let level = store.level(on: scope)
        List {
            ForEach(CommentRules.threads(comments), id: \.comment.id) { thread in
                row(thread.comment, level: level, isReply: false)
                ForEach(thread.replies) { reply in row(reply, level: level, isReply: true) }
            }
        }
        .overlay { emptyState }
        .navigationTitle("Comments")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: store.isOnline) { await load() }
        .safeAreaInset(edge: .bottom) {
            if store.isOnline && CommentRules.canWrite(level: level) { composer }
        }
        .confirmationDialog(
            "Delete this comment?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { comment in
            Button("Delete Comment", role: .destructive) { change { try await store.deleteComment(comment) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It is removed for everyone. Replies to it are removed too.")
        }
    }

    // MARK: Rows

    private func row(_ comment: Comment, level: AccessLevel, isReply: Bool) -> some View {
        let mine = comment.author_id == store.userID
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(mine ? "You" : comment.author?.display_name ?? store.name(of: comment.author_id))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(comment.created_at, format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let body = comment.body { Text(body) }
            if comment.image_path != nil {
                Label("Photo", systemImage: "photo").font(.caption).foregroundStyle(.secondary)
            }
            if comment.audio_path != nil {
                Label("Voice Message", systemImage: "waveform").font(.caption).foregroundStyle(.secondary)
            }
            if comment.is_hidden {
                Label("Hidden from everyone but admins", systemImage: "eye.slash")
                    .font(.caption).foregroundStyle(Color("Warning"))
            }
        }
        .padding(.leading, isReply ? 20 : 0)
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .trailing) {
            if store.isOnline && CommentRules.canDelete(comment, by: store.userID, level: level) {
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = comment }
            }
            if store.isOnline && store.isAdmin {
                hideButton(comment)
            }
        }
        .swipeActions(edge: .leading) {
            if store.isOnline && CommentRules.canWrite(level: level) {
                Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(to: comment) }.tint(.accentColor)
            }
        }
        .contextMenu {
            if store.isOnline && CommentRules.canWrite(level: level) {
                Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(to: comment) }
            }
            if store.isOnline && store.isAdmin { hideButton(comment) }
            if store.isOnline && CommentRules.canDelete(comment, by: store.userID, level: level) {
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = comment }
            }
        }
    }

    private func hideButton(_ comment: Comment) -> some View {
        Button(
            comment.is_hidden ? "Show" : "Hide", systemImage: comment.is_hidden ? "eye" : "eye.slash"
        ) {
            change { try await store.setCommentHidden(comment, hidden: !comment.is_hidden) }
        }
        .tint(.orange)
    }

    @ViewBuilder private var emptyState: some View {
        if !store.isOnline {
            ContentUnavailableView(
                "Comments Need a Connection", systemImage: "wifi.slash",
                description: Text("Comments are read and written online. Your other changes are saved on this iPhone."))
        } else if let loadError {
            ContentUnavailableView(
                "Couldn’t Load Comments", systemImage: "exclamationmark.bubble", description: Text(loadError))
        } else if loaded && comments.isEmpty {
            ContentUnavailableView(
                "No Comments", systemImage: "bubble.left.and.bubble.right",
                description: Text("Comments here are seen by everyone with access to “\(scope.name)”."))
        } else if !loaded {
            ProgressView()
        }
    }

    // MARK: Writing

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let replyingTo {
                HStack {
                    Text("Replying to \(replyingTo.author?.display_name ?? store.name(of: replyingTo.author_id))")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel Reply", systemImage: "xmark.circle.fill") { self.replyingTo = nil }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(replyingTo == nil ? "Add a Comment" : "Reply", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.roundedBorder)
                    .focused($writing)
                    .accessibilityIdentifier("comments.field")
                Button("Post", systemImage: "arrow.up.circle.fill", action: post)
                    .labelStyle(.iconOnly).font(.title2)
                    .disabled(CommentRules.normalized(draft) == nil || store.busy)
                    .accessibilityIdentifier("comments.post")
            }
            if draft.count > CommentRules.maximumLength {
                Text("Use at most \(CommentRules.maximumLength) characters.").font(.caption)
                    .foregroundStyle(Color("Warning"))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func reply(to comment: Comment) {
        replyingTo = comment
        writing = true
    }
    private func post() {
        let text = draft
        let parent = replyingTo
        change {
            try await store.addComment(text, on: scope, replyingTo: parent)
            draft = ""
            replyingTo = nil
        }
    }

    // MARK: Loading

    /// Runs a change, then reloads, so the list shows what the server has.
    private func change(_ operation: @escaping @MainActor () async throws -> Void) {
        store.run {
            try await operation()
            await load()
        }
    }
    private func load() async {
        guard store.isOnline else { return }
        do {
            comments = try await store.comments(on: scope)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        loaded = true
    }
}

/// The row that opens a place's comments, with their number as a badge while online (comments are not kept on the
/// phone). The number is read again when the screen comes back, so new comments count.
struct CommentsSection: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    @State private var count: Int?

    var body: some View {
        Section {
            NavigationLink {
                CommentsView(scope: scope)
            } label: {
                Label("Comments", systemImage: "bubble.left.and.bubble.right")
            }
            .badge(store.isOnline ? count ?? 0 : 0)
            .accessibilityIdentifier("comments.open")
            .task(id: store.isOnline) { await load() }
            .onAppear { Task { await load() } }
        }
    }

    private func load() async {
        guard store.isOnline else {
            count = nil
            return
        }
        count = try? await store.commentCount(on: scope)
    }
}
