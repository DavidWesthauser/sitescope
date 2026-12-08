import PhotosUI
import SwiftUI

/// The comments of one project, house or room, as the `comments` table defines them: anyone who can see the place
/// writes and replies, with a photo and/or a voice message if they like; authors delete their own, the responsible
/// person any; admins hide and show them again. Online only, like everything that isn't inside a room. Photos and
/// voice messages are files in the storage-bucket (`image_path`, `audio_path`). Laid out like YouTube's comments:
/// avatar, name and time, the text, Reply and a menu; replies fold out under their comment. The composer is in
/// `CommentsView+Composer`, so the state is internal instead of private.
struct CommentsView: View {
    @Environment(Store.self) var store
    let scope: AccessScope
    @State var comments: [Comment] = []
    @State var loaded = false
    @State var loadError: String?
    @State var draft = ""
    @State var replyingTo: Comment?
    @State var deleting: Comment?
    @FocusState var writing: Bool
    @State var photo: Data?
    @State var voice: Data?
    @State var photoSelection: PhotosPickerItem?
    @State var pickingPhoto = false
    @State var takingPhoto = false
    /// Top-level comments whose replies are shown.
    @State var expanded: Set<UUID> = []
    @State var recorder = VoiceRecorder()
    @State var player = VoicePlayer()
    static var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        let level = store.level(on: scope)
        List {
            ForEach(CommentRules.threads(comments), id: \.comment.id) { thread in
                row(thread.comment, level: level, isReply: false, replies: thread.replies.count)
                if expanded.contains(thread.comment.id) {
                    ForEach(thread.replies) { reply in row(reply, level: level, isReply: true) }
                }
            }
        }
        .listStyle(.plain)
        .overlay { emptyState }
        .navigationTitle("Comments")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text("Comments").font(.headline)
                    if loaded { Text(verbatim: "\(comments.count)").font(.headline).foregroundStyle(.secondary) }
                }
            }
        }
        .refreshable { await load() }
        .task(id: store.isOnline) { await load() }
        .safeAreaInset(edge: .bottom) {
            if store.isOnline && CommentRules.canWrite(level: level) { composer }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoSelection, matching: .images)
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            photoSelection = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                    let jpeg = ImageHeader.jpeg(from: data)
                else {
                    store.report("This photo can’t be used.")
                    return
                }
                photo = jpeg
            }
        }
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraPicker { taken in
                photo = taken.jpegData(compressionQuality: 1).flatMap(ImageHeader.jpeg(from:))
            }.ignoresSafeArea()
        }
        .onDisappear {
            recorder.cancel()
            player.stop()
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

    func author(of comment: Comment) -> String {
        comment.author_id == store.userID
            ? "You".localized : comment.author?.display_name ?? store.name(of: comment.author_id)
    }

    func row(_ comment: Comment, level: AccessLevel, isReply: Bool, replies: Int = 0) -> some View {
        let canWrite = store.isOnline && CommentRules.canWrite(level: level)
        let canDelete = store.isOnline && CommentRules.canDelete(comment, by: store.userID, level: level)
        let canHide = store.isOnline && store.isAdmin
        return HStack(alignment: .top, spacing: 12) {
            CommentAvatar(name: author(of: comment), size: isReply ? 28 : 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(verbatim: author(of: comment)).font(.footnote.weight(.semibold))
                    Text(verbatim: "·").font(.footnote).foregroundStyle(.secondary)
                    Text(comment.created_at, format: .relative(presentation: .named))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let body = comment.body { Text(verbatim: body).font(.subheadline) }
                if let path = comment.image_path { CommentPhoto(path: path) }
                if let path = comment.audio_path { CommentVoice(player: player, path: path) }
                if comment.is_hidden {
                    Label("Hidden from everyone but admins", systemImage: "eye.slash")
                        .font(.caption).foregroundStyle(Color("Warning"))
                }
                HStack(spacing: 0) {
                    if canWrite {
                        Button {
                            reply(to: comment)
                        } label: {
                            Text("Reply").font(.footnote.weight(.semibold)).padding(.trailing, 16)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .accessibilityIdentifier("comments.reply")
                    }
                    Spacer(minLength: 0)
                    if canDelete || canHide {
                        Menu {
                            if canHide { hideButton(comment) }
                            if canDelete {
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = comment }
                            }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .accessibilityLabel("More")
                    }
                }
                if replies > 0 {
                    let open = expanded.contains(comment.id)
                    Button {
                        if open { expanded.remove(comment.id) } else { expanded.insert(comment.id) }
                    } label: {
                        Label(
                            replies == 1 ? "1 reply".localized : String(format: "%lld replies".localized, replies),
                            systemImage: open ? "chevron.up" : "chevron.down"
                        )
                        .font(.footnote.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("comments.replies")
                }
            }
        }
        .padding(.leading, isReply ? 48 : 0)
        .listRowSeparator(.hidden)
        .contextMenu {
            if canWrite { Button("Reply", systemImage: "arrowshape.turn.up.left") { reply(to: comment) } }
            if canHide { hideButton(comment) }
            if canDelete { Button("Delete", systemImage: "trash", role: .destructive) { deleting = comment } }
        }
    }

    func hideButton(_ comment: Comment) -> some View {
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

    // MARK: Loading

    /// Runs a change, then reloads, so the list shows what the server has.
    func change(_ operation: @escaping @MainActor () async throws -> Void) {
        store.run {
            try await operation()
            await load()
        }
    }
    func load() async {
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
