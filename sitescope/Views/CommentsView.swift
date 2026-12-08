import PhotosUI
import SwiftUI

/// The comments of one project, house or room, as the `comments` table defines them: anyone who can see the place
/// writes and replies, with a photo and/or a voice message if they like; authors delete their own, the responsible
/// person any; admins hide and show them again. Online only, like everything that isn't inside a room. Photos and
/// voice messages are files in the storage-bucket (`image_path`, `audio_path`). Laid out like YouTube's comments:
/// avatar, name and time, the text, Reply and a menu; replies fold out under their comment.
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
    @State private var photo: Data?
    @State private var voice: Data?
    @State private var photoSelection: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var takingPhoto = false
    /// Top-level comments whose replies are shown.
    @State private var expanded: Set<UUID> = []
    @StateObject private var recorder = VoiceRecorder()
    @StateObject private var player = VoicePlayer()
    private static var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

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
                    store.error = "This photo can’t be used."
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

    private func author(of comment: Comment) -> String {
        comment.author_id == store.userID
            ? "You".localized : comment.author?.display_name ?? store.name(of: comment.author_id)
    }

    private func row(_ comment: Comment, level: AccessLevel, isReply: Bool, replies: Int = 0) -> some View {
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
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
            }
            if photo != nil || voice != nil || recorder.isRecording { attachments }
            HStack(alignment: .bottom, spacing: 4) {
                CommentAvatar(name: store.myProfile?.display_name ?? "?", size: 32).padding(.bottom, 6)
                    .padding(.trailing, 4)
                Menu {
                    Button("Photo Library", systemImage: "photo.on.rectangle") { pickingPhoto = true }
                    if Self.hasCamera {
                        Button("Take Photo", systemImage: "camera") { takingPhoto = true }
                    }
                } label: {
                    Image(systemName: "photo").font(.title3).frame(width: 44, height: 44)
                }
                .disabled(recorder.isRecording)
                .accessibilityLabel("Add Photo")
                .accessibilityIdentifier("comments.addPhoto")
                Button {
                    toggleRecording()
                } label: {
                    Image(systemName: recorder.isRecording ? "stop.circle.fill" : "mic").font(.title3)
                        .foregroundStyle(recorder.isRecording ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                        .frame(width: 44, height: 44)
                }
                .disabled(voice != nil && !recorder.isRecording)
                .accessibilityLabel(recorder.isRecording ? "Stop Recording" : "Record Voice Message")
                .accessibilityIdentifier("comments.record")
                TextField(replyingTo == nil ? "Add a comment…" : "Add a reply…", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 20))
                    .focused($writing)
                    .accessibilityIdentifier("comments.field")
                Button("Post", systemImage: "arrow.up.circle.fill", action: post)
                    .labelStyle(.iconOnly).font(.title).frame(width: 44, height: 44)
                    .disabled(
                        !CommentRules.canPost(draft, hasAttachment: photo != nil || voice != nil) || store.busy
                            || recorder.isRecording
                    )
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

    /// What will be posted with the text: the photo, the voice message or the running recording.
    private var attachments: some View {
        HStack(spacing: 10) {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topTrailing) {
                        Button("Remove Photo", systemImage: "xmark.circle.fill") { self.photo = nil }
                            .labelStyle(.iconOnly).foregroundStyle(.white, .black.opacity(0.6))
                            .offset(x: 6, y: -6)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Attached photo")
            }
            if recorder.isRecording {
                Label {
                    Text(Duration.seconds(recorder.elapsed), format: .time(pattern: .minuteSecond)).monospacedDigit()
                } icon: {
                    Image(systemName: "record.circle").foregroundStyle(.red)
                        .symbolEffect(.pulse, isActive: true)
                }
                .font(.subheadline)
                .accessibilityLabel("Recording")
            } else if let voice {
                HStack(spacing: 6) {
                    CommentDraftVoice(player: player, data: voice)
                    Button("Remove Voice Message", systemImage: "xmark.circle.fill") {
                        player.stop()
                        self.voice = nil
                    }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    private func toggleRecording() {
        if recorder.isRecording {
            voice = recorder.stop()
            if voice == nil { store.error = "The recording was too short." }
        } else {
            player.stop()
            Task {
                do { try await recorder.start() } catch { store.error = error.localizedDescription }
            }
        }
    }

    private func reply(to comment: Comment) {
        // Replies go to the thread's top comment, and the thread opens so the new reply is seen.
        expanded.insert(comment.parent_id ?? comment.id)
        replyingTo = comment
        writing = true
    }
    private func post() {
        let text = draft
        let parent = replyingTo
        let photo = photo
        let voice = voice
        player.stop()
        change {
            try await store.addComment(text, photo: photo, voice: voice, on: scope, replyingTo: parent)
            draft = ""
            replyingTo = nil
            self.photo = nil
            self.voice = nil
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

/// A place's comments as a card, like under a YouTube video: "Comments" with their number and the newest comment;
/// tapping opens all of them in a sheet. Read again when the sheet closes, so new comments show.
struct CommentsSection: View {
    @EnvironmentObject var store: Store
    let scope: AccessScope
    @State private var comments: [Comment]?
    @State private var showing = false

    private var newest: Comment? {
        comments?.filter { $0.parent_id == nil }.max { $0.created_at < $1.created_at }
    }

    var body: some View {
        Section {
            Button {
                showing = true
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Comments").font(.headline)
                        if let comments { Text(verbatim: "\(comments.count)").foregroundStyle(.secondary) }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                    }
                    if !store.isOnline {
                        Text("Comments need a connection.").font(.subheadline).foregroundStyle(.secondary)
                    } else if let newest {
                        HStack(alignment: .top, spacing: 10) {
                            CommentAvatar(
                                name: newest.author?.display_name ?? store.name(of: newest.author_id), size: 26)
                            Text(verbatim: preview(of: newest)).font(.subheadline).lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    } else if comments != nil {
                        HStack(spacing: 10) {
                            CommentAvatar(name: store.myProfile?.display_name ?? "?", size: 26)
                            Text("Add a comment…").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("comments.open")
        }
        .task(id: store.isOnline) { await load() }
        .sheet(isPresented: $showing, onDismiss: reload) {
            NavigationStack {
                CommentsView(scope: scope)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showing = false }.fontWeight(.semibold)
                        }
                    }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .environmentObject(store)
        }
    }

    private func preview(of comment: Comment) -> String {
        if let body = comment.body { return body }
        return (comment.image_path != nil ? "Photo" : "Voice Message").localized
    }

    private func reload() { Task { await load() } }
    private func load() async {
        guard store.isOnline else {
            comments = nil
            return
        }
        comments = try? await store.comments(on: scope)
    }
}

/// A round avatar with the person's initial, in a colour that stays the same for a name.
struct CommentAvatar: View {
    let name: String
    let size: CGFloat
    var body: some View {
        let palette: [Color] = [.blue, .teal, .indigo, .orange, .pink, .green, .purple, .brown]
        let index = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % palette.count
        Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(palette[index].gradient, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The voice message about to be posted: play it back before sending.
private struct CommentDraftVoice: View {
    @ObservedObject var player: VoicePlayer
    let data: Data
    var body: some View {
        let playing = player.playing == "draft"
        Button {
            player.toggle("draft", data: data)
        } label: {
            Label {
                Text(Duration.seconds(VoicePlayer.duration(of: data) ?? 0), format: .time(pattern: .minuteSecond))
                    .monospacedDigit()
            } icon: {
                Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
            }
            .font(.subheadline)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.tint.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? "Stop voice message" : "Play voice message")
    }
}
