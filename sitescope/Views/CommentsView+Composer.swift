import PhotosUI
import SwiftUI

/// Writing a comment or reply: text, photo and voice message.
extension CommentsView {
    var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let replyingTo {
                HStack {
                    Text("Replying to \(replyingTo.author?.display_name ?? appModel.name(of: replyingTo.author_id))")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel Reply", systemImage: "xmark.circle.fill") { self.replyingTo = nil }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
            }
            if photo != nil || voice != nil || recorder.isRecording { attachments }
            HStack(alignment: .bottom, spacing: 4) {
                CommentAvatar(name: appModel.myProfile?.display_name ?? "?", size: 32).padding(.bottom, 6)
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
                        !CommentRules.canPost(draft, hasAttachment: photo != nil || voice != nil) || appModel.busy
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
    var attachments: some View {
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

    func toggleRecording() {
        if recorder.isRecording {
            voice = recorder.stop()
            if voice == nil { appModel.report("The recording was too short.") }
        } else {
            player.stop()
            Task {
                do { try await recorder.start() } catch { appModel.report(error) }
            }
        }
    }

    func reply(to comment: Comment) {
        // Replies go to the thread's top comment, and the thread opens so the new reply is seen.
        expanded.insert(comment.parent_id ?? comment.id)
        replyingTo = comment
        writing = true
    }
    func post() {
        let text = draft
        let parent = replyingTo
        let photo = photo
        let voice = voice
        player.stop()
        change {
            try await appModel.addComment(text, photo: photo, voice: voice, on: scope, replyingTo: parent)
            draft = ""
            replyingTo = nil
            self.photo = nil
            self.voice = nil
        }
    }
}

/// The voice message about to be posted: play it back before sending.
private struct CommentDraftVoice: View {
    var player: VoicePlayer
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
