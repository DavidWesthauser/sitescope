import AVFoundation
import SwiftUI

/// A comment's photo: a thumbnail that opens full screen.
struct CommentPhoto: View {
    @Environment(AppViewModel.self) var appModel
    let path: String
    @State private var image: UIImage?
    @State private var failed = false
    @State private var showing = false

    var body: some View {
        Group {
            if let image {
                Button {
                    showing = true
                } label: {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(maxWidth: 220, maxHeight: 160).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo")
                .accessibilityHint("Opens the photo")
            } else if failed {
                Label("Photo unavailable", systemImage: "photo").font(.caption).foregroundStyle(.secondary)
            } else {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary).frame(width: 160, height: 110)
                    .overlay { ProgressView() }
                    .accessibilityLabel("Loading photo")
            }
        }
        .task(id: path) {
            if let data = try? await appModel.commentFile(path), let loaded = UIImage(data: data) {
                image = loaded
            } else {
                failed = true
            }
        }
        .fullScreenCover(isPresented: $showing) {
            NavigationStack {
                ZStack {
                    Color.black.ignoresSafeArea()
                    if let image { Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Photo") }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showing = false } }
                }
                .toolbarBackground(.visible, for: .navigationBar)
            }
            .preferredColorScheme(.dark)
        }
    }
}

/// A comment's voice message: play or stop, with its length.
struct CommentVoice: View {
    @Environment(AppViewModel.self) var appModel
    var player: VoicePlayer
    let path: String
    @State private var data: Data?
    @State private var failed = false

    var body: some View {
        let playing = player.playing == path
        Button {
            if let data { player.toggle(path, data: data) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill").font(.title2)
                Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: playing)
                if let data, let duration = VoicePlayer.duration(of: data) {
                    Text(Duration.seconds(duration), format: .time(pattern: .minuteSecond)).monospacedDigit()
                } else if failed {
                    Text("Voice message unavailable")
                } else {
                    ProgressView()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.tint.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(data == nil)
        .accessibilityLabel(playing ? "Stop voice message" : "Play voice message")
        .task(id: path) {
            data = try? await appModel.commentFile(path)
            failed = data == nil
        }
    }
}
