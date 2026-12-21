import AVFoundation
import MediaPlayer
import UIKit

/// Plays the count using stitched recordings.
///
/// Numbers are rendered into PCM buffers a few seconds ahead and scheduled on
/// an `AVAudioPlayerNode`. Each buffer contains the number's words plus its
/// trailing pause, so the queue plays back gaplessly — including while the app
/// is in the background with the screen off (`UIBackgroundModes: audio` and the
/// `.playback` audio session).
@MainActor
@Observable
final class CountEngine {
    enum Phase: Equatable {
        case idle
        case playing
        case paused
        case finished
    }

    struct ScheduledNumber: Equatable {
        let number: Int
        let start: TimeInterval
        let end: TimeInterval
    }

    // MARK: - Published state

    private(set) var phase: Phase = .idle
    private(set) var currentNumber: Int = Vocabulary.minNumber
    private(set) var elapsed: TimeInterval = 0
    private(set) var errorMessage: String?

    /// The configuration of the current (or most recent) run.
    private(set) var runStart: Int = Vocabulary.minNumber
    private(set) var runEnd: Int?
    private(set) var runDuration: TimeInterval?
    private(set) var runDirection: CountDirection = .up
    private(set) var requestedWordGap: Double = AppSettings.defaultWordGap
    private(set) var requestedNumberGap: Double = AppSettings.defaultNumberGap

    // MARK: - Capabilities

    /// Timing controls apply to buffers that have not been queued yet.
    var numberGap: Double = AppSettings.defaultNumberGap
    var wordGap: Double = AppSettings.defaultWordGap

    static let lookaheadSeconds: TimeInterval = 4.0
    static let maximumQueuedBuffers = 10
    static let minimumQueuedBuffers = 2

    // MARK: - Private audio state

    @ObservationIgnored private let builder: AudioPhraseBuilder
    @ObservationIgnored private weak var library: VoiceLibrary?
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let format: AVAudioFormat

    @ObservationIgnored private var timeline: [ScheduledNumber] = []
    @ObservationIgnored private var scheduledDuration: TimeInterval = 0
    @ObservationIgnored private var playedCount = 0
    @ObservationIgnored private var nextNumber = Vocabulary.minNumber
    @ObservationIgnored private var reachedEnd = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var elapsedBase: TimeInterval = 0
    @ObservationIgnored private var resumedAt: Date?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var wasPlayingBeforeInterruption = false
    @ObservationIgnored private var lastNowPlayingNumber = -1

    init(builder: AudioPhraseBuilder = AudioPhraseBuilder()) {
        self.builder = builder
        self.format = builder.format
        setupAudioGraph()
        setupRemoteCommands()
        observeInterruptions()
    }

    deinit {
        timer?.invalidate()
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    // MARK: - Audio graph setup

    private func setupAudioGraph() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
    }

    private func startEngineIfNeeded() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func configureNowPlayingCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.stopCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePause() }
            return .success
        }
    }

    private func setupRemoteCommands() {
        configureNowPlayingCommands()
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let rawValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                self?.handleInterruption(rawValue: rawValue, optionsRaw: optionsRaw)
            }
        }
    }

    private func handleInterruption(rawValue: UInt?, optionsRaw: UInt) {
        guard let rawValue, let type = AVAudioSession.InterruptionType(rawValue: rawValue) else { return }
        switch type {
        case .began:
            if phase == .playing {
                wasPlayingBeforeInterruption = true
                pause()
            } else {
                wasPlayingBeforeInterruption = false
            }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            if wasPlayingBeforeInterruption, options.contains(.shouldResume), phase == .paused {
                resume()
            }
            wasPlayingBeforeInterruption = false
        @unknown default:
            break
        }
    }

    // MARK: - Derived state

    var hasStarted: Bool {
        phase == .playing || phase == .paused
    }

    var isDescending: Bool {
        runDirection == .down
    }

    /// Progress from 0...1 for runs with an end number or duration. Nil while
    /// idle or when counting without a limit (the free plan).
    var fractionComplete: Double? {
        switch phase {
        case .idle:
            return nil
        case .finished:
            return (runEnd != nil || runDuration != nil) ? 1 : nil
        case .playing, .paused:
            if let end = runEnd {
                let total = max(1, isDescending ? runStart - end + 1 : end - runStart + 1)
                let completed = isDescending ? runStart - currentNumber + 1 : currentNumber - runStart + 1
                return Double(min(max(completed, 0), total)) / Double(total)
            }
            if let duration = runDuration, duration > 0 {
                return min(max(elapsed / duration, 0), 1)
            }
            return nil
        }
    }

    var totalNumbers: Int? {
        runEnd.map { isDescending ? max(0, runStart - $0 + 1) : max(0, $0 - runStart + 1) }
    }

    /// Estimated seconds left; nil for unlimited (free) runs and before start.
    var remainingSeconds: TimeInterval? {
        guard phase != .idle else { return nil }
        if let duration = runDuration {
            return max(0, duration - elapsed)
        }
        if let end = runEnd {
            if phase == .finished { return 0 }
            guard !timeline.isEmpty, scheduledDuration > 0 else { return nil }
            let average = scheduledDuration / Double(timeline.count)
            let remainingNumbers = isDescending ? max(0, currentNumber - end) : max(0, end - currentNumber)
            return Double(remainingNumbers) * average
        }
        return nil
    }

    // MARK: - Public controls

    /// Starts counting. Returns false and sets `errorMessage` if the library is
    /// incomplete or the audio session cannot start.
    ///
    /// The free plan always counts up from 1 and never stops on its own;
    /// `isPro` gates the custom start number, end number, duration limit, and
    /// counting down.
    @discardableResult
    func start(
        library: VoiceLibrary,
        isPro: Bool,
        mode: CountMode,
        startNumber: Int,
        endNumber: Int,
        duration: TimeInterval,
        numberGap: Double,
        wordGap: Double,
        direction: CountDirection = .up
    ) -> Bool {
        self.library = library
        errorMessage = nil

        let missing = library.missingWords
        guard missing.isEmpty else {
            errorMessage = missing.count == 1
                ? "Record 1 more word in Voice to start counting."
                : "Record \(missing.count) more words in Voice to start counting."
            return false
        }

        stopInternal(resetRunState: false)

        let clampedStart = min(max(startNumber, Vocabulary.minNumber), Vocabulary.maxNumber)
        let clampedEnd = min(max(endNumber, Vocabulary.minNumber), Vocabulary.maxNumber)
        let clampedDuration = min(max(duration, AppSettings.minDuration), AppSettings.maxDuration)

        let effectiveStart: Int
        let effectiveEnd: Int?
        let effectiveDuration: TimeInterval?
        let effectiveDirection: CountDirection

        if isPro, direction == .down {
            effectiveStart = clampedStart
            effectiveDirection = .down
            switch mode {
            case .end:
                effectiveEnd = min(clampedStart, clampedEnd)
                effectiveDuration = nil
            case .duration:
                effectiveEnd = nil
                effectiveDuration = clampedDuration
            }
        } else if isPro {
            effectiveStart = clampedStart
            effectiveDirection = .up
            switch mode {
            case .end:
                effectiveEnd = max(clampedStart, clampedEnd)
                effectiveDuration = nil
            case .duration:
                effectiveEnd = nil
                effectiveDuration = clampedDuration
            }
        } else {
            effectiveStart = Vocabulary.minNumber
            effectiveEnd = nil
            effectiveDuration = nil
            effectiveDirection = .up
        }

        runStart = effectiveStart
        runEnd = effectiveEnd
        runDuration = effectiveDuration
        runDirection = effectiveDirection
        requestedNumberGap = Self.clampNumberGap(numberGap)
        requestedWordGap = Self.clampWordGap(wordGap)
        self.numberGap = requestedNumberGap
        self.wordGap = requestedWordGap

        currentNumber = effectiveStart
        elapsed = 0
        elapsedBase = 0
        resumedAt = nil
        timeline = []
        scheduledDuration = 0
        playedCount = 0
        nextNumber = effectiveStart
        reachedEnd = false
        lastNowPlayingNumber = -1

        generation += 1
        let activeGeneration = generation

        do {
            try startEngineIfNeeded()
        } catch {
            errorMessage = "Couldn't start audio playback. Check that your device isn't on silent mode and try again."
            resetRunState()
            return false
        }

        phase = .playing
        pump(gen: activeGeneration)

        guard !timeline.isEmpty, phase == .playing, errorMessage == nil else {
            let message = errorMessage ?? "Couldn't prepare the first number. Try re-recording your words."
            stopInternal(resetRunState: false)
            errorMessage = message
            resetRunState()
            return false
        }

        player.play()
        resumedAt = Date()
        startTimer()
        UIApplication.shared.isIdleTimerDisabled = true
        updateNowPlaying(force: true)
        return true
    }

    func stop() {
        guard phase != .idle else { return }
        stopInternal(resetRunState: true)
    }

    func pause() {
        guard phase == .playing else { return }
        if let resumedAt {
            elapsedBase += max(0, Date().timeIntervalSince(resumedAt))
        }
        self.resumedAt = nil
        elapsed = elapsedBase
        player.pause()
        phase = .paused
        stopTimer()
        updateNowPlaying(force: true)
    }

    func resume() {
        guard phase == .paused else { return }
        do {
            try startEngineIfNeeded()
        } catch {
            errorMessage = "Couldn't resume audio playback."
            return
        }
        if !player.isPlaying {
            player.play()
        }
        resumedAt = Date()
        phase = .playing
        startTimer()
        pump(gen: generation)
        updateNowPlaying(force: true)
    }

    func togglePause() {
        switch phase {
        case .playing: pause()
        case .paused: resume()
        default: break
        }
    }

    func updateGaps(numberGap: Double, wordGap: Double) {
        self.numberGap = Self.clampNumberGap(numberGap)
        self.wordGap = Self.clampWordGap(wordGap)
    }

    private static func clampNumberGap(_ value: Double) -> Double {
        min(max(value, AppSettings.numberGapRange.lowerBound), AppSettings.numberGapRange.upperBound)
    }

    private static func clampWordGap(_ value: Double) -> Double {
        min(max(value, AppSettings.wordGapRange.lowerBound), AppSettings.wordGapRange.upperBound)
    }

    // MARK: - Scheduling

    private var currentPosition: TimeInterval {
        if phase == .playing, let resumedAt {
            return elapsedBase + max(0, Date().timeIntervalSince(resumedAt))
        }
        return elapsedBase
    }

    /// Fills the player queue so it covers `lookaheadSeconds` of upcoming audio.
    private func pump(gen: Int) {
        guard gen == generation, phase == .playing || phase == .paused else { return }
        guard let library else { return }

        let position = currentPosition

        while true {
            if phase != .playing && phase != .paused { return }
            if reachedEnd { break }

            let unplayed = timeline.count - playedCount
            let queuedAhead = scheduledDuration - position
            if unplayed >= Self.maximumQueuedBuffers { break }
            if unplayed >= Self.minimumQueuedBuffers && queuedAhead >= Self.lookaheadSeconds { break }

            if let duration = runDuration, scheduledDuration >= duration {
                reachedEnd = true
                break
            }
            if isDescending {
                guard nextNumber >= Vocabulary.minNumber else {
                    reachedEnd = true
                    break
                }
                if let end = runEnd, nextNumber < end {
                    reachedEnd = true
                    break
                }
            } else {
                guard nextNumber <= Vocabulary.maxNumber else {
                    reachedEnd = true
                    break
                }
                if let end = runEnd, nextNumber > end {
                    reachedEnd = true
                    break
                }
            }

            let number = nextNumber
            let buffer: AVAudioPCMBuffer
            do {
                guard let made = try builder.makeBuffer(
                    number: number,
                    clips: library.clips,
                    wordGap: wordGap,
                    numberGap: numberGap
                ) else {
                    reachedEnd = true
                    break
                }
                buffer = made
            } catch let error as PhraseError {
                switch error {
                case .missingClip(let key):
                    let word = Vocabulary.wordsByID[key]?.spoken.capitalized ?? "a word"
                    failPlayback(message: "“\(word)” is missing or unreadable. Re-record it in Voice, then try again.")
                case .emptyAudio:
                    failPlayback(message: "One of your recordings was silent or too short. Re-record it in Voice, then try again.")
                case .bufferAllocationFailed:
                    failPlayback(message: "Couldn't prepare the audio for \(Vocabulary.formatted(number)).")
                }
                return
            } catch {
                failPlayback(message: "Couldn't prepare the audio for \(Vocabulary.formatted(number)).")
                return
            }

            let duration = Double(buffer.frameLength) / AudioPhraseBuilder.sampleRate
            let slot = ScheduledNumber(
                number: number,
                start: scheduledDuration,
                end: scheduledDuration + duration
            )
            timeline.append(slot)
            scheduledDuration += duration
            nextNumber += isDescending ? -1 : 1

            let scheduledGeneration = gen
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.bufferFinished(gen: scheduledGeneration)
                }
            }
        }
    }

    private func bufferFinished(gen: Int) {
        guard gen == generation else { return }
        guard phase == .playing || phase == .paused else { return }

        playedCount = min(playedCount + 1, max(timeline.count, playedCount + 1))

        if reachedEnd && playedCount >= timeline.count {
            finishPlayback(gen: gen)
            return
        }
        if phase == .playing {
            pump(gen: gen)
        }
        if reachedEnd && playedCount >= timeline.count {
            finishPlayback(gen: gen)
        }
    }

    // MARK: - Timer & display updates

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard phase == .playing, let resumedAt, generation > 0 else { return }
        let gen = generation
        elapsed = elapsedBase + max(0, Date().timeIntervalSince(resumedAt))

        if let slot = timeline.last(where: { $0.start <= elapsed }) {
            if slot.number != currentNumber {
                currentNumber = slot.number
                updateNowPlaying()
            }
        }

        pump(gen: gen)
        guard gen == generation else { return }

        // Safety net: if a completion callback is late, finish shortly after the
        // queued audio has certainly been played.
        if reachedEnd, elapsed >= scheduledDuration + 0.4 {
            let lastNumber = timeline.last?.number
            finishPlayback(gen: gen, overrideLastNumber: lastNumber)
        }
    }

    private func finishPlayback(gen: Int, overrideLastNumber: Int? = nil) {
        guard gen == generation else { return }
        generation += 1
        player.stop()
        engine.stop()
        stopTimer()

        if let last = overrideLastNumber ?? timeline.last?.number {
            currentNumber = last
        }
        elapsed = min(max(elapsed, 0), scheduledDuration)
        playedCount = timeline.count
        phase = .finished
        resumedAt = nil
        UIApplication.shared.isIdleTimerDisabled = false
        clearNowPlaying()
    }

    private func failPlayback(message: String) {
        generation += 1
        player.stop()
        engine.stop()
        stopTimer()
        errorMessage = message
        UIApplication.shared.isIdleTimerDisabled = false
        clearNowPlaying()
        resetRunState()
    }

    private func stopInternal(resetRunState reset: Bool) {
        generation += 1
        player.stop()
        engine.stop()
        stopTimer()
        resumedAt = nil
        if reset {
            elapsedBase = 0
            elapsed = 0
            phase = .idle
            currentNumber = runStart
            timeline = []
            scheduledDuration = 0
            playedCount = 0
            nextNumber = runStart
            reachedEnd = false
            lastNowPlayingNumber = -1
        }
        UIApplication.shared.isIdleTimerDisabled = false
        clearNowPlaying()
    }

    private func resetRunState() {
        phase = .idle
        elapsedBase = 0
        elapsed = 0
        resumedAt = nil
        currentNumber = runStart
        timeline = []
        scheduledDuration = 0
        playedCount = 0
        nextNumber = runStart
        reachedEnd = false
        lastNowPlayingNumber = -1
    }

    // MARK: - Now Playing

    private func updateNowPlaying(force: Bool = false) {
        if !force, currentNumber == lastNowPlayingNumber { return }
        lastNowPlayingNumber = currentNumber

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "Counting in your voice",
            MPMediaItemPropertyArtist: "Counting Myself · \(Vocabulary.formatted(currentNumber))",
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed
        ]
        if let end = runEnd {
            let prefix = runDirection == .down ? "Counting down · " : ""
            info[MPMediaItemPropertyAlbumTitle] = "\(prefix)\(Vocabulary.formatted(runStart)) – \(Vocabulary.formatted(end))"
            if let plannedDuration = totalNumbers.flatMap({ total -> TimeInterval? in
                guard !timeline.isEmpty, scheduledDuration > 0 else { return nil }
                return Double(total) * (scheduledDuration / Double(max(timeline.count, 1)))
            }) {
                info[MPMediaItemPropertyPlaybackDuration] = plannedDuration
            }
        } else if let duration = runDuration {
            info[MPMediaItemPropertyAlbumTitle] = "Timer · \(TimeFormat.long(duration))"
            info[MPMediaItemPropertyPlaybackDuration] = duration
        } else {
            info[MPMediaItemPropertyAlbumTitle] = "Counting from 1"
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = phase == .playing ? .playing : .paused
    }

    private func clearNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
