import AVFoundation
import Foundation

/// Creates a complete set of clips with the system text-to-speech voice so the
/// app can be tried before recording 30 words (and so every feature can be
/// exercised on a simulator without a microphone). Only words that are missing
/// are generated; user recordings are never overwritten.
@MainActor
@Observable
final class SampleVoiceService {
    private(set) var isGenerating = false
    private(set) var completed = 0
    private(set) var total = 0
    private(set) var errorMessage: String?

    @ObservationIgnored private var activeSynthesizer: AVSpeechSynthesizer?

    var progress: Double {
        total > 0 ? Double(completed) / Double(total) : 0
    }

    func clearError() {
        errorMessage = nil
    }

    func fillMissing(into library: VoiceLibrary) async {
        guard !isGenerating else { return }
        let missing = library.missingWords
        guard !missing.isEmpty else { return }

        isGenerating = true
        errorMessage = nil
        completed = 0
        total = missing.count

        defer {
            isGenerating = false
            activeSynthesizer = nil
        }

        for word in missing {
            let destination = library.recordingsURL.appendingPathComponent("\(word.id).caf")
            do {
                try await Self.generateClip(spoken: word.spoken, to: destination) { [weak self] synthesizer in
                    self?.activeSynthesizer = synthesizer
                }
                library.refresh()
                completed += 1
            } catch {
                try? FileManager.default.removeItem(at: destination)
                errorMessage = "The sample voice couldn't be created. You can still record with your own voice."
                library.refresh()
                return
            }
        }
        library.refresh()
    }

    // MARK: - Speech synthesis

    private static func generateClip(
        spoken: String,
        to destination: URL,
        holdSynthesizer: (AVSpeechSynthesizer) -> Void
    ) async throws {
        try? FileManager.default.removeItem(at: destination)

        let utterance = AVSpeechUtterance(string: spoken)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.43
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        let synthesizer = AVSpeechSynthesizer()
        holdSynthesizer(synthesizer)

        let buffers: [AVAudioPCMBuffer] = try await withCheckedThrowingContinuation { continuation in
            let capture = TTSCapture(continuation: continuation)
            synthesizer.write(utterance) { buffer in
                capture.receive(buffer)
            }
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                capture.timeout()
            }
        }

        try write(buffers: buffers, to: destination)
        _ = synthesizer
    }

    private static func write(buffers: [AVAudioPCMBuffer], to url: URL) throws {
        guard let first = buffers.first else {
            throw SampleVoiceError.emptyOutput
        }
        let format = first.format
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )

        for buffer in buffers {
            if buffer.format == file.processingFormat {
                try file.write(from: buffer)
            } else if let converted = convert(buffer: buffer, to: file.processingFormat) {
                try file.write(from: converted)
            }
        }
    }

    private static func convert(buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * max(ratio, 1.0)) + 512
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }

        var supplied = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            if supplied {
                status.pointee = .endOfStream
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard conversionError == nil, output.frameLength > 0 else { return nil }
        return output
    }
}

/// Thread-safe bridge between the speech synthesizer's buffer callback and an
/// async continuation. Buffers are copied because the callback's buffer is only
/// guaranteed for the duration of the callback.
private final class TTSCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers: [AVAudioPCMBuffer] = []
    private var continuation: CheckedContinuation<[AVAudioPCMBuffer], Error>?
    private var finished = false

    init(continuation: CheckedContinuation<[AVAudioPCMBuffer], Error>) {
        self.continuation = continuation
    }

    func receive(_ buffer: AVAudioBuffer?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else {
            finished = true
            let collected = buffers
            let pending = continuation
            continuation = nil
            buffers = []
            lock.unlock()
            pending?.resume(returning: collected)
            return
        }
        if let copy = Self.copy(buffer) {
            buffers.append(copy)
        }
        lock.unlock()
    }

    func timeout() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let pending = continuation
        continuation = nil
        buffers = []
        lock.unlock()
        pending?.resume(throwing: SampleVoiceError.timedOut)
    }

    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let output = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        output.frameLength = buffer.frameLength
        let channels = Int(buffer.format.channelCount)
        let frames = Int(buffer.frameLength)
        let bytes = frames * MemoryLayout<Float>.size

        if let source = buffer.floatChannelData, let destination = output.floatChannelData {
            for channel in 0..<channels {
                memcpy(destination[channel], source[channel], bytes)
            }
            return output
        }
        if let source = buffer.int16ChannelData, let destination = output.int16ChannelData {
            let count = frames * MemoryLayout<Int16>.size
            for channel in 0..<channels {
                memcpy(destination[channel], source[channel], count)
            }
            return output
        }
        if let source = buffer.int32ChannelData, let destination = output.int32ChannelData {
            let count = frames * MemoryLayout<Int32>.size
            for channel in 0..<channels {
                memcpy(destination[channel], source[channel], count)
            }
            return output
        }
        return nil
    }
}

enum SampleVoiceError: LocalizedError {
    case emptyOutput
    case timedOut

    var errorDescription: String? {
        switch self {
        case .emptyOutput: return "The sample voice produced no audio."
        case .timedOut: return "The sample voice took too long to respond."
        }
    }
}
