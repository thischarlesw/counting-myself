import AVFoundation
import XCTest
@testable import CountingMyself

@MainActor
final class AudioPhraseBuilderTests: XCTestCase {
    // MARK: - Clip preparation

    func testPrepareTrimsSilenceNormalisesAndFades() throws {
        let sampleRate = 44_100
        var raw = [Float](repeating: 0, count: sampleRate / 10)
        raw += TestAudio.toneSamples(seconds: 0.1, amplitude: 0.25, frequency: 440)
        raw += [Float](repeating: 0, count: sampleRate / 10)

        let prepared = try AudioPhraseBuilder.prepare(rawSamples: raw)

        // Exactly the tone plus the 8 ms pre-roll and 20 ms post-roll, with
        // silence removed.
        let expected = 4_410
            + Int(AudioPhraseBuilder.preRollSeconds * Double(sampleRate))
            + Int(AudioPhraseBuilder.postRollSeconds * Double(sampleRate))
        XCTAssertEqual(prepared.count, expected, accuracy: 20)

        // Peak normalised to targetPeak (0.25 -> 0.88 needs a 3.52x gain).
        let peak = prepared.map { abs($0) }.max() ?? 0
        XCTAssertEqual(peak, AudioPhraseBuilder.targetPeak, accuracy: 0.01)

        // Equal-power fade-in starts at silence.
        XCTAssertEqual(prepared.first ?? 1, 0, accuracy: 0.0001)
    }

    func testPrepareQuietClipGainIsCapped() throws {
        var raw = TestAudio.toneSamples(seconds: 0.1, amplitude: 0.01, frequency: 440)
        raw.append(contentsOf: [Float](repeating: 0, count: 100))
        let prepared = try AudioPhraseBuilder.prepare(rawSamples: raw)
        let peak = prepared.map { abs($0) }.max() ?? 0
        XCTAssertEqual(peak, 0.08, accuracy: 0.005)
    }

    func testPrepareRejectsSilenceAndEmptyInput() {
        XCTAssertThrowsError(try AudioPhraseBuilder.prepare(rawSamples: [])) { error in
            XCTAssertEqual(error as? PhraseError, .emptyAudio)
        }
        XCTAssertThrowsError(try AudioPhraseBuilder.prepare(rawSamples: [Float](repeating: 0, count: 10_000))) { error in
            XCTAssertEqual(error as? PhraseError, .emptyAudio)
        }
        XCTAssertThrowsError(try AudioPhraseBuilder.prepare(rawSamples: [Float](repeating: 0.0001, count: 10_000))) { error in
            XCTAssertEqual(error as? PhraseError, .emptyAudio)
        }
    }

    // MARK: - Resampling

    func testResampleChangesLengthProportionally() {
        let input = TestAudio.toneSamples(seconds: 0.5, amplitude: 0.5, frequency: 220, sampleRate: 22_050)
        let output = AudioPhraseBuilder.resample(input, from: 22_050, to: 44_100)
        XCTAssertEqual(output.count, input.count * 2, accuracy: 2)
        let peak = output.map { abs($0) }.max() ?? 0
        XCTAssertEqual(peak, 0.5, accuracy: 0.03)
        XCTAssertTrue(output.allSatisfy { $0.isFinite })
    }

    func testResampleIsIdentityAtMatchingRate() {
        let input: [Float] = [0, 0.5, -0.5, 0.25]
        XCTAssertEqual(AudioPhraseBuilder.resample(input, from: 44_100, to: 44_100), input)
    }

    // MARK: - Rendering

    func testRenderExactFrameCountsForGaps() throws {
        let builder = AudioPhraseBuilder()
        let clips = Array(repeating: [Float](repeating: 0.25, count: 1_000), count: 3)
        let overlap = Int((AudioPhraseBuilder.overlapSeconds * 44_100).rounded()) // 529

        // 12 ms gap equals the overlap, so words sit back to back.
        let contiguous = try XCTUnwrap(builder.render(clips: clips, wordGap: 0.012, trailingGap: 0.01))
        let trailing = Int((0.01 * 44_100).rounded())
        XCTAssertEqual(Int(contiguous.frameLength), 3_000 + trailing)

        // Zero gap: 12 ms of crossfade overlap between each pair.
        let squeezed = try XCTUnwrap(builder.render(clips: clips, wordGap: 0, trailingGap: 0.01))
        XCTAssertEqual(Int(squeezed.frameLength), 3_000 - 2 * overlap + trailing)
        let samples = squeezed.floatChannelData![0]
        // In the overlap both words sum (0.25 + 0.25 = 0.5).
        XCTAssertEqual(samples[Int((1_000 - overlap + 10) + trailing * 0)], Float(0.5), accuracy: 0.0001)
        // Outside the overlap the signal is just one word.
        XCTAssertEqual(samples[10], Float(0.25), accuracy: 0.0001)

        // A 50 ms gap opens (2205 - 529) frames of silence between words.
        let relaxed = try XCTUnwrap(builder.render(clips: clips, wordGap: 0.05, trailingGap: 0.01))
        let gapFrames = Int((0.05 * 44_100).rounded())
        XCTAssertEqual(Int(relaxed.frameLength), 3_000 + 2 * (gapFrames - overlap) + trailing)
        let relaxedSamples = relaxed.floatChannelData![0]
        XCTAssertEqual(relaxedSamples[Int((1_000 + (gapFrames - overlap) - 100) + 0)], Float(0), accuracy: 0.0001)
    }

    func testRenderScalesDownOverlappingWordsInsteadOfClipping() throws {
        let builder = AudioPhraseBuilder()
        let loud = Array(repeating: Float(0.8), count: 1_000)
        let buffer = try XCTUnwrap(builder.render(clips: [loud, loud], wordGap: 0, trailingGap: 0))
        let samples = (0..<Int(buffer.frameLength)).map { abs(buffer.floatChannelData![0][$0]) }
        let peak = samples.max() ?? 0
        XCTAssertLessThanOrEqual(peak, 0.9801, "Output must never exceed full scale")
        XCTAssertGreaterThan(peak, 0.97, "Output should use the available headroom")
    }

    func testRenderEmptyClipsReturnsNil() throws {
        let builder = AudioPhraseBuilder()
        XCTAssertNil(try builder.render(clips: [], wordGap: 0.05, trailingGap: 0.8))
        XCTAssertNil(try builder.render(clips: [[], []], wordGap: 0.05, trailingGap: 0.8))
    }

    func testRenderSkipsEmptyClips() throws {
        let builder = AudioPhraseBuilder()
        let buffer = try XCTUnwrap(builder.render(clips: [[], [Float](repeating: 0.2, count: 400)], wordGap: 0.05, trailingGap: 0.0))
        XCTAssertEqual(Int(buffer.frameLength), 400)
    }

    // MARK: - Full phrase

    func testMakeBufferStitchesRealClipsAndHonoursGaps() throws {
        let root = try TestAudio.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.18)
        XCTAssertTrue(library.isComplete)

        let builder = AudioPhraseBuilder()
        let tight = try XCTUnwrap(builder.makeBuffer(number: 999, clips: library.clips, wordGap: 0.0, numberGap: 0.2))
        let loose = try XCTUnwrap(builder.makeBuffer(number: 999, clips: library.clips, wordGap: 0.25, numberGap: 1.2))

        let tightDuration = Double(tight.frameLength) / AudioPhraseBuilder.sampleRate
        let looseDuration = Double(loose.frameLength) / AudioPhraseBuilder.sampleRate

        // "nine hundred ninety nine" has 4 words but only 2 user-paced joins:
        // "ninety" → "nine" is a compound pair and always crossfades tightly.
        // The other 0.25 s difference is the 1.0 s longer pause between numbers.
        let expectedDifference = 2 * 0.25 + 1.0
        XCTAssertEqual(looseDuration - tightDuration, expectedDifference, accuracy: 0.01)
        XCTAssertGreaterThan(tightDuration, 0.7)

        let peak = (0..<Int(tight.frameLength)).map { abs(tight.floatChannelData![0][$0]) }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.8)
        XCTAssertLessThanOrEqual(peak, 0.99)
    }

    func testSqueezedPhraseIsShorterThanRelaxedPhrase() throws {
        let root = try TestAudio.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.18)

        let builder = AudioPhraseBuilder()
        let squeezed = try XCTUnwrap(builder.makeBuffer(number: 1_005, clips: library.clips, wordGap: 0.0, numberGap: 0.5))
        let airy = try XCTUnwrap(builder.makeBuffer(number: 1_005, clips: library.clips, wordGap: 0.25, numberGap: 0.5))
        XCTAssertGreaterThan(airy.frameLength, squeezed.frameLength)
        // "one thousand five" has 3 words, so at most two gaps are squeezed.
        let difference = Double(airy.frameLength - squeezed.frameLength) / AudioPhraseBuilder.sampleRate
        XCTAssertEqual(difference, 2 * 0.25, accuracy: 0.03)
    }

    func testTensPlusOnesAlwaysUseTightCompoundLink() throws {
        let root = try TestAudio.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.1)

        let builder = AudioPhraseBuilder()

        // "twenty one" and "ninety nine" are single compound words: changing
        // the word gap must not insert a pause between the tens and the ones.
        for number in [21, 42, 99] {
            let tight = try XCTUnwrap(builder.makeBuffer(number: number, clips: library.clips, wordGap: 0.0, numberGap: 0.5))
            let airy = try XCTUnwrap(builder.makeBuffer(number: number, clips: library.clips, wordGap: 0.25, numberGap: 0.5))
            XCTAssertEqual(tight.frameLength, airy.frameLength, "\(number) should be unaffected by word gap")
        }

        // A compound pair inside a larger number still keeps the gap at its
        // other joins: "twenty one thousand" = [twenty, one, thousand].
        let tight = try XCTUnwrap(builder.makeBuffer(number: 21_000, clips: library.clips, wordGap: 0.0, numberGap: 0.5))
        let airy = try XCTUnwrap(builder.makeBuffer(number: 21_000, clips: library.clips, wordGap: 0.25, numberGap: 0.5))
        let difference = Double(airy.frameLength - tight.frameLength) / AudioPhraseBuilder.sampleRate
        XCTAssertEqual(difference, 0.25, accuracy: 0.02, "Only the ones→thousand join should open up")
    }

    func testPrepareTrimsQuietLeadingRoomToneAndClicks() throws {
        let sampleRate = 44_100
        let tone = TestAudio.toneSamples(seconds: 0.1, amplitude: 0.25, frequency: 440)
        let expectedCount = tone.count
            + Int(AudioPhraseBuilder.preRollSeconds * Double(sampleRate))
            + Int(AudioPhraseBuilder.postRollSeconds * Double(sampleRate))

        // Quiet hum before the word: its samples sit above the old raw peak
        // threshold, but its RMS envelope is far below speech.
        var hum = TestAudio.toneSamples(seconds: 0.3, amplitude: 0.01, frequency: 220)
        hum += [Float](repeating: 0, count: sampleRate / 100)
        hum += tone
        hum += [Float](repeating: 0, count: sampleRate / 10)
        let fromHum = try AudioPhraseBuilder.prepare(rawSamples: hum)
        XCTAssertEqual(Double(fromHum.count), Double(expectedCount), accuracy: 10, "Leading hum should be trimmed")
        XCTAssertEqual(fromHum.last ?? 1, 0, accuracy: 0.0001)

        // A single loud click in otherwise silent lead-in should be ignored.
        var click = [Float](repeating: 0, count: sampleRate / 10)
        click[10] = 0.2
        click += [Float](repeating: 0, count: sampleRate / 10)
        click += tone
        click += [Float](repeating: 0, count: sampleRate / 10)
        let fromClick = try AudioPhraseBuilder.prepare(rawSamples: click)
        XCTAssertEqual(Double(fromClick.count), Double(expectedCount), accuracy: 10, "A click before the word should be trimmed")
    }

    func testPrepareRemovesIsolatedTrackpadClicksAroundSpeech() throws {
        let sampleRate = 44_100
        let clickFrames = Int(0.020 * Double(sampleRate)) // two 10 ms windows
        let click = (0..<clickFrames).map { Float($0.isMultiple(of: 2) ? 0.9 : -0.9) }
        let tone = TestAudio.toneSamples(seconds: 0.12, amplitude: 0.25, frequency: 440)
        let expectedCount = tone.count
            + Int(AudioPhraseBuilder.preRollSeconds * Double(sampleRate))
            + Int(AudioPhraseBuilder.postRollSeconds * Double(sampleRate))

        var raw = [Float](repeating: 0, count: sampleRate / 10)
        raw += click
        raw += [Float](repeating: 0, count: Int(0.06 * Double(sampleRate)))
        raw += tone
        raw += [Float](repeating: 0, count: Int(0.06 * Double(sampleRate)))
        raw += click
        raw += [Float](repeating: 0, count: sampleRate / 10)

        let prepared = try AudioPhraseBuilder.prepare(rawSamples: raw)
        XCTAssertEqual(Double(prepared.count), Double(expectedCount), accuracy: 10, "Both clicks should be cut away")
        XCTAssertEqual(prepared.first ?? 1, 0, accuracy: 0.001)
        XCTAssertEqual(prepared.last ?? 1, 0, accuracy: 0.001)
    }

    func testLoudClickDoesNotHideOrQuietTheVoice() throws {
        let sampleRate = 44_100
        let clickFrames = Int(0.020 * Double(sampleRate))
        let click = (0..<clickFrames).map { Float($0.isMultiple(of: 2) ? 0.9 : -0.9) }
        let tone = TestAudio.toneSamples(seconds: 0.12, amplitude: 0.06, frequency: 440)
        let expectedCount = tone.count
            + Int(AudioPhraseBuilder.preRollSeconds * Double(sampleRate))
            + Int(AudioPhraseBuilder.postRollSeconds * Double(sampleRate))

        var raw = [Float](repeating: 0, count: sampleRate / 10)
        raw += click
        raw += [Float](repeating: 0, count: Int(0.06 * Double(sampleRate)))
        raw += tone
        raw += [Float](repeating: 0, count: sampleRate / 10)

        let prepared = try AudioPhraseBuilder.prepare(rawSamples: raw)
        XCTAssertEqual(Double(prepared.count), Double(expectedCount), accuracy: 10)
        // The click is muted before normalisation, so gain is based on the
        // quiet voice (capped at 8x) rather than the loud click.
        let peak = prepared.map { abs($0) }.max() ?? 0
        XCTAssertEqual(peak, 0.48, accuracy: 0.02)
    }

    func testPrepareTrimsSteadyRoomNoiseBeforeAndAfterWord() throws {
        let sampleRate = 44_100
        // Steady low-frequency room tone (RMS ~0.021) that is louder than a
        // threshold taken relative to the voice alone would allow. It must not
        // keep the pause before the word in the clip.
        let roomNoise = TestAudio.toneSamples(seconds: 0.8, amplitude: 0.03, frequency: 120)
        let tone = TestAudio.toneSamples(seconds: 0.12, amplitude: 0.25, frequency: 440)
        let trailingNoise = TestAudio.toneSamples(seconds: 0.2, amplitude: 0.03, frequency: 120)
        let raw = roomNoise + tone + trailingNoise

        let expectedCount = tone.count
            + Int(AudioPhraseBuilder.preRollSeconds * Double(sampleRate))
            + Int(AudioPhraseBuilder.postRollSeconds * Double(sampleRate))
        let prepared = try AudioPhraseBuilder.prepare(rawSamples: raw)

        XCTAssertEqual(Double(prepared.count), Double(expectedCount), accuracy: 20)
        // The clip opens with the short pre-roll, not with the noisy pause.
        XCTAssertTrue(prepared.prefix(200).allSatisfy { abs($0) < 0.0001 })
        let peak = prepared.map { abs($0) }.max() ?? 0
        XCTAssertEqual(peak, AudioPhraseBuilder.targetPeak, accuracy: 0.01)
    }

    func testPrepareRejectsRecordingContainingOnlyAClick() {
        let click = (0..<882).map { Float($0.isMultiple(of: 2) ? 0.9 : -0.9) }
        XCTAssertThrowsError(try AudioPhraseBuilder.prepare(rawSamples: click)) { error in
            XCTAssertEqual(error as? PhraseError, .emptyAudio)
        }
    }

    func testMakeBufferThrowsForMissingClip() throws {
        let builder = AudioPhraseBuilder()
        XCTAssertThrowsError(try builder.makeBuffer(number: 42, clips: [:], wordGap: 0.05, numberGap: 0.8)) { error in
            XCTAssertEqual(error as? PhraseError, .missingClip("ten_40"))
        }
    }

    func testMakeBufferHandlesEveryTokenKindInVocabulary() throws {
        let root = try TestAudio.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.1)

        let builder = AudioPhraseBuilder()
        // Every word must be usable in at least one number.
        for token in Vocabulary.all.map(\.id) {
            XCTAssertNotNil(library.clips[token], "Missing fixture for \(token)")
        }
        for number in [0, 1, 10, 11, 20, 21, 100, 101, 110, 111, 999, 1_000, 1_005, 12_345, 999_999] {
            XCTAssertNoThrow(try builder.makeBuffer(number: number, clips: library.clips, wordGap: 0.05, numberGap: 0.8), "Failed for \(number)")
        }
    }

    func testClipCacheHitsAndInvalidates() throws {
        let root = try TestAudio.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.1)

        let builder = AudioPhraseBuilder()
        let clip = try XCTUnwrap(library.clips["digit_1"])
        let first = try builder.samples(for: clip)
        let second = try builder.samples(for: clip)
        XCTAssertEqual(first, second)

        builder.invalidate(key: clip.key)
        let third = try builder.samples(for: clip)
        XCTAssertEqual(first, third)
    }
}
