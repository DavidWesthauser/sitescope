import AVFoundation
import SwiftUI

/// Records one voice message as AAC in an M4A file, at most `maximumDuration` long.
@MainActor final class VoiceRecorder: ObservableObject {
    static let maximumDuration: TimeInterval = 120
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("comment-voice.m4a")

    /// Asks for the microphone the first time. Throws when it is denied.
    func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw AppError.message("Allow the microphone for sitescope in Settings to record voice messages.")
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
        try session.setActive(true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        guard recorder.record(forDuration: Self.maximumDuration) else {
            throw AppError.message("Recording couldn’t start.")
        }
        self.recorder = recorder
        isRecording = true
        elapsed = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let recorder = self.recorder else { return }
                self.elapsed = recorder.currentTime
                if !recorder.isRecording { self.isRecording = false }
            }
        }
    }

    /// Ends the recording and returns it, or nil when it is shorter than half a second.
    func stop() -> Data? {
        timer?.invalidate()
        timer = nil
        let duration = recorder?.currentTime ?? elapsed
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard duration >= 0.5 || elapsed >= 0.5 else { return nil }
        return try? Data(contentsOf: url)
    }

    func cancel() { _ = stop() }
}

/// Plays one voice message at a time.
@MainActor final class VoicePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: String?
    private var player: AVAudioPlayer?

    func toggle(_ key: String, data: Data) {
        if playing == key {
            stop()
            return
        }
        stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.play()
            self.player = player
            playing = key
        } catch {
            playing = nil
        }
    }
    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }

    static func duration(of data: Data) -> TimeInterval? { (try? AVAudioPlayer(data: data))?.duration }
}

/// A comment's photo: a thumbnail that opens full screen.
struct CommentPhoto: View {
    @EnvironmentObject var store: Store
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
            if let data = try? await store.commentFile(path), let loaded = UIImage(data: data) {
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
    @EnvironmentObject var store: Store
    @ObservedObject var player: VoicePlayer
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
            data = try? await store.commentFile(path)
            failed = data == nil
        }
    }
}
