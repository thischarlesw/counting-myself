import AVFoundation
import Foundation
@testable import CountingMyself

/// Generates short synthetic clips so audio tests never depend on recorded
/// files or a microphone.
enum TestAudio {
    static let sampleRate: Double = 44_100

    static func toneSamples(seconds: Double, amplitude: Float = 0.5, frequency: Double = 330, sampleRate: Double = 44_100) -> [Float] {
        let count = max(1, Int(seconds * sampleRate))
        return (0..<count).map { index in
            amplitude * Float(sin(2 * Double.pi * frequency * Double(index) / sampleRate))
        }
    }

    @discardableResult
    static func writeTone(
        to url: URL,
        seconds: Double = 0.18,
        amplitude: Float = 0.5,
        frequency: Double = 330,
        sampleRate: Double = 44_100
    ) throws -> URL {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw NSError(domain: "TestAudio", code: 1)
        }
        let samples = toneSamples(seconds: seconds, amplitude: amplitude, frequency: frequency, sampleRate: sampleRate)
        let frames = AVAudioFrameCount(samples.count)
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw NSError(domain: "TestAudio", code: 2)
        }
        buffer.frameLength = frames
        buffer.floatChannelData![0].update(from: samples, count: samples.count)
        try file.write(from: buffer)
        return url
    }

    /// Fills a `VoiceLibrary` with one tone clip per vocabulary word.
    @MainActor
    static func fillLibrary(_ library: VoiceLibrary, seconds: Double = 0.18) throws {
        try FileManager.default.createDirectory(at: library.recordingsURL, withIntermediateDirectories: true)
        for (index, word) in Vocabulary.all.enumerated() {
            let url = library.recordingsURL.appendingPathComponent("\(word.id).caf")
            try writeTone(to: url, seconds: seconds, amplitude: 0.5, frequency: 220 + Double(index) * 17)
        }
        library.refresh()
    }

    static func makeTempDirectory(prefix: String = "counting-tests") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
