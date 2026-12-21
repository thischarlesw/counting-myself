import AVFoundation
import Foundation

/// Loads recordings, trims and normalises them, and stitches a number's words
/// into a single gapless PCM buffer.
///
/// Naturalness comes from five things:
///   1. Leading and trailing silence in each recording is trimmed using a short
///      RMS envelope, so room tone, breaths and clicks before a word are cut
///      away even when they are louder than a simple sample threshold (keeping
///      a tiny pre-roll and a short decay tail so words are not clipped).
///   2. Short, isolated bursts — such as a trackpad or mouse click captured by
///      the microphone — are detected as loud islands shorter than any spoken
///      word and muted before trimming. This applies to every recording, not
///      just new ones, because it happens when a clip is prepared for playback.
///   3. Each clip gets a short equal-power fade at both ends.
///   4. Neighbouring words are placed `wordGap` apart, minus a 12 ms overlap, so
///      a gap of 0 produces a tight crossfade ("nine-hundred-ninety-nine")
///      and larger gaps add air between words.
///   5. A tens word and its following ones digit ("twenty-one") are always
///      linked with the tight crossfade, because they are spoken as one
///      compound word rather than two separate words.
final class AudioPhraseBuilder {
    static let sampleRate: Double = 44_100
    static let overlapSeconds: Double = 0.012
    static let fadeSeconds: Double = 0.008
    static let preRollSeconds: Double = 0.008
    static let postRollSeconds: Double = 0.020
    static let envelopeWindowSeconds: Double = 0.010
    static let speechThresholdRatio: Float = 0.08
    static let minimumSpeechThreshold: Float = 0.003
    /// A loud click can be much louder than the voice. Capping the threshold
    /// keeps quiet speech detectable instead of raising the bar above it.
    static let maximumSpeechThreshold: Float = 0.020
    /// Quietest fifth of the clip estimates the room tone. Speech must rise
    /// clearly above it so a noisy pause before the word is trimmed too.
    static let noiseFloorPercentile: Double = 0.20
    static let noiseFloorMultiplier: Float = 2.0
    /// Ignore the noise gate when the clip has no quiet stretches at all (a
    /// continuous sound), where the percentile is just speech level.
    static let maximumNoiseGateRatio: Float = 0.85
    /// Spoken words last far longer than this many 10 ms windows (40 ms).
    static let minimumSpeechWindows = 4
    /// Merge loud windows across tiny dips so syllables stay in one island.
    static let mergeGapWindows = 1
    static let clickPaddingWindows = 1
    static let targetPeak: Float = 0.88
    static let maximumGain: Float = 8.0

    let format: AVAudioFormat

    private struct CachedClip {
        let modified: Date
        let samples: [Float]
    }

    private var cache: [String: CachedClip] = [:]

    init() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1) else {
            fatalError("Could not create the standard audio format")
        }
        self.format = format
    }

    func invalidateCache() {
        cache.removeAll()
    }

    func invalidate(key: String) {
        cache.removeValue(forKey: key)
    }

    // MARK: - Building

    /// Builds the full phrase for `number`, including `numberGap` seconds of
    /// silence after the final word. Returns nil only when the phrase would be
    /// empty.
    func makeBuffer(
        number: Int,
        clips: [String: VoiceLibrary.Clip],
        wordGap: Double,
        numberGap: Double
    ) throws -> AVAudioPCMBuffer? {
        let tokens = Vocabulary.tokens(for: number)
        let clipSamples: [[Float]] = try tokens.map { token in
            guard let clip = clips[token] else {
                throw PhraseError.missingClip(token)
            }
            return try samples(for: clip)
        }

        // One gap per join. Index 0 is unused; each later entry is the gap
        // before that word. Compound pairs (tens + ones) use the tight link.
        let gaps: [Double] = tokens.indices.map { index in
            guard index > 0 else { return wordGap }
            return Vocabulary.isCompoundPair(previous: tokens[index - 1], next: tokens[index])
                ? Vocabulary.compoundWordGap
                : wordGap
        }
        return try render(clips: clipSamples, wordGaps: gaps, wordGap: wordGap, trailingGap: numberGap)
    }

    /// Builds a phrase from prepared word samples. Exposed for tests.
    ///
    /// `wordGaps` optionally overrides the gap before each clip (index 0 is
    /// ignored); entries that are missing fall back to `wordGap`.
    func render(
        clips: [[Float]],
        wordGaps: [Double]? = nil,
        wordGap: Double,
        trailingGap: Double
    ) throws -> AVAudioPCMBuffer? {
        // Keep the original clip positions so per-join gaps stay aligned even
        // if an entry is empty.
        let indexed = clips.enumerated().filter { !$0.element.isEmpty }
        let nonEmpty = indexed.map(\.element)
        let originalIndices = indexed.map(\.offset)
        guard !nonEmpty.isEmpty else { return nil }

        let sampleRate = Self.sampleRate
        let overlapFrames = Int((Self.overlapSeconds * sampleRate).rounded())
        let trailingFrames = Int((max(0, trailingGap) * sampleRate).rounded())

        var starts: [Int] = []
        starts.reserveCapacity(nonEmpty.count)
        var previousEnd = 0

        for (position, clip) in nonEmpty.enumerated() {
            let start: Int
            if position == 0 {
                start = 0
            } else {
                let originalIndex = originalIndices[position]
                let joinGap: Double
                if let wordGaps, wordGaps.indices.contains(originalIndex) {
                    joinGap = wordGaps[originalIndex]
                } else {
                    joinGap = wordGap
                }
                let gapFrames = Int((max(0, joinGap) * sampleRate).rounded())
                // gap - overlap: 0 gap overlaps by 12 ms; 12 ms gap is
                // contiguous; larger gaps open silence between words.
                start = max(0, previousEnd + gapFrames - overlapFrames)
            }
            starts.append(start)
            previousEnd = start + clip.count
        }

        let totalFrames = previousEnd + trailingFrames
        guard totalFrames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames)),
              let destination = buffer.floatChannelData?[0] else {
            throw PhraseError.bufferAllocationFailed
        }
        buffer.frameLength = AVAudioFrameCount(totalFrames)
        destination.initialize(repeating: 0, count: totalFrames)

        for (clip, start) in zip(nonEmpty, starts) {
            for index in 0..<clip.count {
                destination[start + index] += clip[index]
            }
        }

        // Tight crossfades can make two overlapping words sum above full scale.
        // Rather than letting the output clip, scale the whole phrase down just
        // enough to keep a little headroom.
        var peak: Float = 0
        for index in 0..<totalFrames {
            let magnitude = abs(destination[index])
            if magnitude > peak { peak = magnitude }
        }
        let ceiling: Float = 0.98
        if peak > ceiling {
            let scale = ceiling / peak
            for index in 0..<totalFrames {
                destination[index] *= scale
            }
        }
        return buffer
    }

    // MARK: - Clip preparation

    /// Returns trimmed, normalised, faded 44.1 kHz mono samples for a clip.
    func samples(for clip: VoiceLibrary.Clip) throws -> [Float] {
        if let cached = cache[clip.key], cached.modified == clip.modified {
            return cached.samples
        }
        let raw = try Self.loadMono44k(url: clip.url)
        let prepared = try Self.prepare(rawSamples: raw)
        cache[clip.key] = CachedClip(modified: clip.modified, samples: prepared)
        return prepared
    }

    /// Loads and prepares a clip for immediate playback (trimmed, declicked,
    /// normalised and faded) without going through the clip cache.
    static func preparedSamples(forFileAt url: URL) throws -> [Float] {
        try prepare(rawSamples: try loadMono44k(url: url))
    }

    /// Reads any AVAudioFile-supported recording (m4a, caf, wav) and returns
    /// mono Float32 samples at 44.1 kHz.
    static func loadMono44k(url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        let frames = Int(file.length)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            throw PhraseError.emptyAudio
        }
        try file.read(into: buffer)
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0, let channels = buffer.floatChannelData else {
            throw PhraseError.emptyAudio
        }

        let channelCount = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: frameCount)
        if channelCount == 1 {
            let source = channels[0]
            for index in 0..<frameCount {
                mono[index] = source[index]
            }
        } else {
            let scale = 1.0 / Float(channelCount)
            for channel in 0..<channelCount {
                let source = channels[channel]
                for index in 0..<frameCount {
                    mono[index] += source[index] * scale
                }
            }
        }

        if abs(format.sampleRate - sampleRate) > 0.5 {
            mono = resample(mono, from: format.sampleRate, to: sampleRate)
        }
        return mono
    }

    /// Linear-interpolation resampler. Recordings are short voice clips, so the
    /// slight high-frequency roll-off is inaudible and the result is fully
    /// deterministic across devices.
    static func resample(_ input: [Float], from sourceRate: Double, to targetRate: Double) -> [Float] {
        guard !input.isEmpty, sourceRate > 0, targetRate > 0 else { return [] }
        if abs(sourceRate - targetRate) < 0.5 { return input }

        let outputCount = max(1, Int((Double(input.count) * targetRate / sourceRate).rounded()))
        let step = sourceRate / targetRate
        var output = [Float](repeating: 0, count: outputCount)
        let lastIndex = input.count - 1

        for index in 0..<outputCount {
            let position = Double(index) * step
            let lower = min(Int(position), lastIndex)
            let upper = min(lower + 1, lastIndex)
            let fraction = Float(position - Double(lower))
            output[index] = input[lower] + (input[upper] - input[lower]) * fraction
        }
        return output
    }

    /// One run of consecutive envelope windows above the speech threshold.
    private struct LoudIsland {
        var first: Int
        var last: Int
        var length: Int { last - first + 1 }
    }

    private static func envelopeLevels(_ samples: [Float], window: Int) -> [Float] {
        var levels: [Float] = []
        levels.reserveCapacity((samples.count + window - 1) / window)
        var start = 0
        while start < samples.count {
            let end = min(start + window, samples.count)
            var sum: Float = 0
            for index in start..<end {
                sum += samples[index] * samples[index]
            }
            levels.append(sqrt(sum / Float(end - start)))
            start = end
        }
        return levels
    }

    private static func loudIslands(in levels: [Float], threshold: Float) -> [LoudIsland] {
        var islands: [LoudIsland] = []
        var start: Int?
        for (index, level) in levels.enumerated() {
            if level > threshold {
                if start == nil { start = index }
            } else if let first = start {
                islands.append(LoudIsland(first: first, last: index - 1))
                start = nil
            }
        }
        if let first = start {
            islands.append(LoudIsland(first: first, last: levels.count - 1))
        }
        return islands
    }

    /// Trims silence, removes short isolated clicks, peak-normalises, and
    /// applies equal-power edge fades.
    static func prepare(rawSamples raw: [Float]) throws -> [Float] {
        guard !raw.isEmpty else { throw PhraseError.emptyAudio }

        // Use a short RMS envelope instead of a single-sample threshold. A
        // click, pop, breath or steady room tone has a tiny window RMS next to
        // a spoken word, so it is easier to separate even when one sample is
        // loud. The reference is the loudest window, capped so a very loud
        // click cannot push the threshold above quiet speech.
        let window = max(1, Int(envelopeWindowSeconds * sampleRate))
        let levels = envelopeLevels(raw, window: window)
        guard let reference = levels.max(), reference > 0.0005 else {
            throw PhraseError.emptyAudio
        }

        // Estimate steady room tone from the quietest windows and require the
        // voice to rise clearly above it. Without this, fan noise, microphone
        // hiss or a noisy pause between pressing Record and speaking can sit
        // above a threshold relative to the voice alone, so the whole pause is
        // kept and every number starts late.
        let sorted = levels.sorted()
        let floorIndex = Int(Double(sorted.count - 1) * noiseFloorPercentile)
        let noiseFloor = sorted[floorIndex]
        let noiseGate = noiseFloor * noiseFloorMultiplier
        let usableNoiseGate = noiseGate < reference * maximumNoiseGateRatio ? noiseGate : 0
        let speechGate = max(
            min(reference * speechThresholdRatio, maximumSpeechThreshold),
            minimumSpeechThreshold
        )
        let threshold = max(speechGate, usableNoiseGate)

        let rawIslands = loudIslands(in: levels, threshold: threshold)
        guard !rawIslands.isEmpty else { throw PhraseError.emptyAudio }

        // Join islands separated only by a tiny dip (a stop consonant or a
        // natural syllable break) so a word is not split into fragments.
        var islands: [LoudIsland] = []
        for island in rawIslands {
            if var previous = islands.last,
               island.first - previous.last - 1 <= mergeGapWindows {
                previous.last = island.last
                islands[islands.count - 1] = previous
            } else {
                islands.append(island)
            }
        }

        // Words are much longer than a click. Only sustained islands count as
        // speech; a take containing just a click is rejected as empty.
        let anchors = islands.filter { $0.length >= minimumSpeechWindows }
        guard let firstAnchor = anchors.first, let lastAnchor = anchors.last else {
            throw PhraseError.emptyAudio
        }

        // Mute short bursts that sit apart from speech. A trackpad click, a
        // mouse click or a UI click captured at the start or end of a take is
        // usually 5–30 ms long and separated from the word by real silence.
        var working = raw
        for island in islands where island.length < minimumSpeechWindows {
            let touchesSpeech = anchors.contains { anchor in
                if anchor.last < island.first {
                    return island.first - anchor.last - 1 <= mergeGapWindows
                }
                if anchor.first > island.last {
                    return anchor.first - island.last - 1 <= mergeGapWindows
                }
                return true
            }
            guard !touchesSpeech else { continue }

            let startWindow = max(0, island.first - clickPaddingWindows)
            let endWindow = min(levels.count - 1, island.last + clickPaddingWindows)
            let startSample = startWindow * window
            let endSample = min(raw.count, (endWindow + 1) * window)
            if startSample < endSample {
                for index in startSample..<endSample {
                    working[index] = 0
                }
            }
        }

        let firstLoud = firstAnchor.first * window
        let lastLoud = min(raw.count - 1, (lastAnchor.last + 1) * window - 1)
        let speechCount = lastLoud - firstLoud + 1
        guard speechCount > 0 else { throw PhraseError.emptyAudio }

        // Keep only the speech span and pad it with digital silence rather
        // than the room noise that happened to sit before/after it. The old
        // behaviour faded that noise in and out, which still sounded like a
        // soft lead-in on every word.
        let preRollFrames = min(Int(preRollSeconds * sampleRate), firstLoud)
        let postRollFrames = min(Int(postRollSeconds * sampleRate), raw.count - 1 - lastLoud)
        var output = [Float](repeating: 0, count: preRollFrames)
        output.append(contentsOf: working[firstLoud...lastLoud])
        output.append(contentsOf: [Float](repeating: 0, count: postRollFrames))

        var peak: Float = 0
        for sample in output {
            let magnitude = abs(sample)
            if magnitude > peak { peak = magnitude }
        }
        guard peak > 0.0005 else { throw PhraseError.emptyAudio }

        let gain = min(targetPeak / peak, maximumGain)
        if abs(gain - 1) > 0.001 {
            for index in 0..<output.count {
                output[index] *= gain
            }
        }

        // Fade the edges of the speech span itself, with silence around it,
        // so starts and ends are click-free without retaining room tone.
        let fadeFrames = min(Int(fadeSeconds * sampleRate), speechCount / 2)
        if fadeFrames > 0 {
            let denominator = Float(fadeFrames)
            let speechStart = preRollFrames
            let speechEnd = preRollFrames + speechCount - 1
            for index in 0..<fadeFrames {
                let weight = sin((Float(index) / denominator) * (.pi / 2))
                output[speechStart + index] *= weight
                output[speechEnd - index] *= weight
            }
        }
        return output
    }

    /// The number of seconds a prepared buffer lasts.
    func duration(of buffer: AVAudioPCMBuffer) -> TimeInterval {
        Double(buffer.frameLength) / Self.sampleRate
    }
}

enum PhraseError: LocalizedError, Equatable {
    case missingClip(String)
    case emptyAudio
    case bufferAllocationFailed

    var errorDescription: String? {
        switch self {
        case .missingClip(let key):
            return "Missing recording for “\(Vocabulary.wordsByID[key]?.spoken ?? key)”."
        case .emptyAudio:
            return "That recording was silent or too short."
        case .bufferAllocationFailed:
            return "Could not prepare the audio buffer."
        }
    }
}
