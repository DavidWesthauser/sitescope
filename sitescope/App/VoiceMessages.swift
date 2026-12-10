import AVFoundation
import Foundation

/// Records one voice message as AAC in an M4A file, at most `maximumDuration` long.
@MainActor @Observable final class VoiceRecorder {
    static let maximumDuration: TimeInterval = 120
    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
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
        // If the session can't be deactivated, other apps' audio stays quiet a little longer; the recording is fine.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard duration >= 0.5 || elapsed >= 0.5 else { return nil }
        // An unreadable file counts as no recording; the composer then says it was too short.
        return try? Data(contentsOf: url)
    }

    func cancel() { _ = stop() }
}

/// Plays one voice message at a time.
@MainActor @Observable final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playing: String?
    @ObservationIgnored private var player: AVAudioPlayer?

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
            // A message that can't be played keeps its Play button, so the user can try again.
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

    /// The length to show, or nil for a file that can't be read (then no length is shown).
    static func duration(of data: Data) -> TimeInterval? { (try? AVAudioPlayer(data: data))?.duration }
}
