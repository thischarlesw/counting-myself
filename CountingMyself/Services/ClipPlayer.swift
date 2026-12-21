import AVFoundation
import Foundation

/// Lightweight single-clip player used for previews in the recorder sheet.
/// It plays the same trimmed, declicked, normalised audio that gets stitched
/// into numbers, so a preview never includes the pause between pressing
/// Record and starting to speak.
@MainActor
@Observable
final class ClipPlayer {
    private(set) var isPlaying = false
    private(set) var playingURL: URL?

    @ObservationIgnored private let builder = AudioPhraseBuilder()
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let node = AVAudioPlayerNode()
    @ObservationIgnored private var generation = 0

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: builder.format)
        engine.prepare()
    }

    func toggle(url: URL) {
        if isPlaying && playingURL == url {
            stop()
        } else {
            play(url: url)
        }
    }

    func play(url: URL) {
        stop()
        do {
            let samples = try AudioPhraseBuilder.preparedSamples(forFileAt: url)
            guard let buffer = makeBuffer(from: samples) else {
                isPlaying = false
                playingURL = nil
                return
            }

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }

            generation += 1
            let token = generation
            node.stop()
            node.scheduleBuffer(
                buffer,
                at: nil,
                options: [],
                completionCallbackType: .dataPlayedBack
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.finishPlayback()
                }
            }
            node.play()
            playingURL = url
            isPlaying = true
        } catch {
            isPlaying = false
            playingURL = nil
        }
    }

    func stop() {
        generation += 1
        node.stop()
        isPlaying = false
        playingURL = nil
    }

    private func finishPlayback() {
        isPlaying = false
        playingURL = nil
    }

    private func makeBuffer(from samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: builder.format,
                  frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for index in samples.indices {
            channel[index] = samples[index]
        }
        return buffer
    }
}
