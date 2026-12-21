import AVFoundation
import Foundation

/// Records one short word clip (up to 3 seconds) and publishes live meter
/// levels for the waveform display.
@MainActor
@Observable
final class VoiceRecorder {
    static let maxDuration: TimeInterval = 3.0
    static let minimumDuration: TimeInterval = 0.15
    private static let maxLevels = 48

    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var levels: [Double] = []
    private(set) var lastError: String?

    @ObservationIgnored var onFinish: ((URL, TimeInterval) -> Void)?
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var startDate: Date?
    @ObservationIgnored private var currentURL: URL?

    func requestPermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }

    func start(url: URL) throws {
        cancel(resetPublished: true)

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        recorder.prepareToRecord()
        guard recorder.record() else {
            throw VoiceRecorderError.couldNotStart
        }

        self.recorder = recorder
        self.currentURL = url
        startDate = Date()
        elapsed = 0
        levels = []
        lastError = nil
        isRecording = true

        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleMeters()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sampleMeters() {
        guard isRecording, let recorder, let startDate else { return }
        recorder.updateMeters()

        // averagePower is in dB, roughly -160...0. Map -52...-4 dB to 0...1 and
        // shape it so quiet speech still moves the waveform.
        let decibels = Double(recorder.averagePower(forChannel: 0))
        let normalized = max(0, min(1, (decibels + 52) / 48))
        let shaped = pow(normalized, 0.6)

        levels.append(shaped)
        if levels.count > Self.maxLevels {
            levels.removeFirst(levels.count - Self.maxLevels)
        }
        elapsed = Date().timeIntervalSince(startDate)

        if elapsed >= Self.maxDuration {
            stopRecording()
        }
    }

    /// Stops an active recording and hands the file to `onFinish`.
    func stopRecording() {
        guard isRecording, let recorder, let url = currentURL else { return }
        recorder.stop()
        timer?.invalidate()
        timer = nil

        let duration = min(startDate.map { Date().timeIntervalSince($0) } ?? elapsed, Self.maxDuration)
        elapsed = duration
        isRecording = false
        self.recorder = nil
        self.currentURL = nil
        startDate = nil

        onFinish?(url, duration)
    }

    /// Aborts the active recording and deletes the partial file. Already
    /// finished takes are managed by the caller.
    func cancel(resetPublished: Bool = true) {
        if isRecording, let recorder {
            recorder.stop()
        }
        timer?.invalidate()
        timer = nil
        if let currentURL {
            try? FileManager.default.removeItem(at: currentURL)
        }
        recorder = nil
        currentURL = nil
        startDate = nil
        isRecording = false
        if resetPublished {
            elapsed = 0
            levels = []
        }
    }
}

enum VoiceRecorderError: LocalizedError {
    case couldNotStart

    var errorDescription: String? {
        switch self {
        case .couldNotStart:
            return "Couldn't start recording. Check that no other app is using the microphone, then try again."
        }
    }
}
