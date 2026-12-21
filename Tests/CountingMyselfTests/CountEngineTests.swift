import AVFoundation
import XCTest
@testable import CountingMyself

@MainActor
final class CountEngineTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        super.setUp()
        root = try! TestAudio.makeTempDirectory(prefix: "engine")
    }

    override func tearDown() {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
        root = nil
        super.tearDown()
    }

    private func startEngine(
        _ engine: CountEngine,
        library: VoiceLibrary,
        isPro: Bool,
        mode: CountMode = .end,
        start: Int = 1,
        end: Int = 10,
        duration: TimeInterval = 30,
        numberGap: Double = 0.5,
        wordGap: Double = 0.0,
        direction: CountDirection = .up
    ) -> Bool {
        engine.start(
            library: library,
            isPro: isPro,
            mode: mode,
            startNumber: start,
            endNumber: end,
            duration: duration,
            numberGap: numberGap,
            wordGap: wordGap,
            direction: direction
        )
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool, timeout: TimeInterval = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return condition()
    }

    func testStartWithoutRecordingsFailsWithHelpfulMessage() {
        let library = VoiceLibrary(rootURL: root)
        let engine = CountEngine()

        let started = startEngine(engine, library: library, isPro: false)

        XCTAssertFalse(started)
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertEqual(engine.errorMessage, "Record 30 more words in Voice to start counting.")
        XCTAssertNil(engine.fractionComplete)
    }

    func testStartWithOneMissingWordNamesTheCount() throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        library.remove(key: "thousand")
        let engine = CountEngine()

        let started = startEngine(engine, library: library, isPro: false)

        XCTAssertFalse(started)
        XCTAssertEqual(engine.errorMessage, "Record 1 more word in Voice to start counting.")
        XCTAssertEqual(engine.phase, .idle)
    }

    func testIdleEngineHasNoProgress() {
        let engine = CountEngine()
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertEqual(engine.currentNumber, 1)
        XCTAssertEqual(engine.elapsed, 0)
        XCTAssertFalse(engine.hasStarted)
        XCTAssertNil(engine.fractionComplete)
        XCTAssertNil(engine.remainingSeconds)
        XCTAssertNil(engine.totalNumbers)
    }

    func testFreeRunAlwaysStartsAtOneAndNeverStopsOnItsOwn() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.08)
        let engine = CountEngine()

        // Even if the caller passes a Pro-style range, the free plan ignores it.
        let started = startEngine(engine, library: library, isPro: false, start: 42, end: 50, numberGap: 0.5)

        XCTAssertTrue(started)
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertEqual(engine.runStart, 1)
        XCTAssertNil(engine.runEnd)
        XCTAssertNil(engine.runDuration)
        XCTAssertNil(engine.totalNumbers)
        XCTAssertNil(engine.fractionComplete, "Unlimited runs show an indeterminate track")
        XCTAssertNil(engine.remainingSeconds)
        XCTAssertEqual(engine.requestedNumberGap, 0.5, accuracy: 0.0001)

        // Runs long enough to pass the configured end of 50 if it were honoured.
        let advanced = await waitUntil({ engine.elapsed > 1.0 })
        XCTAssertTrue(advanced)
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertGreaterThanOrEqual(engine.currentNumber, 1)

        engine.stop()
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertEqual(engine.currentNumber, 1)
        XCTAssertEqual(engine.elapsed, 0)
    }

    func testPauseAndResume() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.08)
        let engine = CountEngine()

        XCTAssertTrue(startEngine(engine, library: library, isPro: true, end: 500, numberGap: 0.5))
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertNotNil(engine.totalNumbers)
        XCTAssertEqual(engine.totalNumbers, 500)

        let played = await waitUntil({ engine.elapsed > 0.25 })
        XCTAssertTrue(played)

        engine.pause()
        XCTAssertEqual(engine.phase, .paused)
        XCTAssertTrue(engine.hasStarted)
        let pausedElapsed = engine.elapsed
        try await Task.sleep(nanoseconds: 350_000_000)
        XCTAssertEqual(engine.elapsed, pausedElapsed, accuracy: 0.001, "Elapsed time must freeze while paused")
        XCTAssertEqual(engine.phase, .paused)

        engine.togglePause()
        XCTAssertEqual(engine.phase, .playing)
        let resumed = await waitUntil({ engine.elapsed > pausedElapsed + 0.15 })
        XCTAssertTrue(resumed)

        engine.stop()
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertFalse(engine.hasStarted)
        XCTAssertNil(engine.fractionComplete)
    }

    func testProEndModeCountsThroughLastNumberAndFinishes() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.06)
        let engine = CountEngine()

        XCTAssertTrue(startEngine(engine, library: library, isPro: true, start: 1, end: 3, numberGap: 0.5))
        XCTAssertEqual(engine.runStart, 1)
        XCTAssertEqual(engine.runEnd, 3)
        XCTAssertNil(engine.runDuration)
        XCTAssertEqual(engine.totalNumbers, 3)
        XCTAssertNotNil(engine.fractionComplete)
        XCTAssertGreaterThan(engine.fractionComplete ?? 0, 0)

        let finished = await waitUntil({ engine.phase == .finished }, timeout: 15)
        XCTAssertTrue(finished, "Engine should finish after the end number")
        XCTAssertEqual(engine.currentNumber, 3)
        XCTAssertEqual(engine.fractionComplete, 1)
        XCTAssertEqual(engine.remainingSeconds, 0)
        XCTAssertFalse(engine.hasStarted)

        // Starting again after finishing returns to the first number.
        XCTAssertTrue(startEngine(engine, library: library, isPro: true, start: 1, end: 2, numberGap: 0.5))
        XCTAssertEqual(engine.phase, .playing)
        XCTAssertEqual(engine.currentNumber, 1)
        engine.stop()
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertEqual(engine.currentNumber, 1)
    }

    func testProRunCanStartAtCustomNumberAndClampsInvalidValues() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.06)
        let engine = CountEngine()

        XCTAssertTrue(startEngine(engine, library: library, isPro: true, start: 42, end: 42, numberGap: 9, wordGap: 9))
        XCTAssertEqual(engine.runStart, 42)
        XCTAssertEqual(engine.runEnd, 42)
        XCTAssertEqual(engine.currentNumber, 42)
        XCTAssertEqual(engine.totalNumbers, 1)
        XCTAssertEqual(engine.requestedNumberGap, 2.0, accuracy: 0.0001)
        XCTAssertEqual(engine.requestedWordGap, 0.25, accuracy: 0.0001)

        let finished = await waitUntil({ engine.phase == .finished }, timeout: 10)
        XCTAssertTrue(finished)
        XCTAssertEqual(engine.currentNumber, 42)
        XCTAssertEqual(engine.fractionComplete, 1)
    }

    func testProCountdownStepsDownAndFinishesAtEnd() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.06)
        let engine = CountEngine()

        XCTAssertTrue(startEngine(
            engine,
            library: library,
            isPro: true,
            start: 5,
            end: 3,
            numberGap: 0.5,
            direction: .down
        ))
        XCTAssertTrue(engine.isDescending)
        XCTAssertEqual(engine.runDirection, .down)
        XCTAssertEqual(engine.runStart, 5)
        XCTAssertEqual(engine.runEnd, 3)
        XCTAssertEqual(engine.currentNumber, 5)
        XCTAssertEqual(engine.totalNumbers, 3)
        XCTAssertNotNil(engine.remainingSeconds)
        XCTAssertGreaterThan(engine.fractionComplete ?? 0, 0)

        // Numbers must never climb above the start while counting down.
        var sawLowerNumber = false
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, engine.phase != .finished {
            XCTAssertLessThanOrEqual(engine.currentNumber, 5)
            XCTAssertGreaterThanOrEqual(engine.currentNumber, 3)
            if engine.currentNumber < 5 { sawLowerNumber = true }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        XCTAssertEqual(engine.phase, .finished, "Countdown should stop after the end number")
        XCTAssertTrue(sawLowerNumber)
        XCTAssertEqual(engine.currentNumber, 3)
        XCTAssertEqual(engine.fractionComplete, 1)
        XCTAssertEqual(engine.remainingSeconds, 0)
    }

    func testFreePlanIgnoresCountdownAndStillCountsUpFromOne() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.08)
        let engine = CountEngine()

        XCTAssertTrue(startEngine(
            engine,
            library: library,
            isPro: false,
            start: 9,
            end: 1,
            numberGap: 0.5,
            direction: .down
        ))
        XCTAssertFalse(engine.isDescending)
        XCTAssertEqual(engine.runDirection, .up)
        XCTAssertEqual(engine.runStart, 1)
        XCTAssertNil(engine.runEnd)
        engine.stop()
    }

    func testCountdownClampsEndToStartAndDurationModeCountsDown() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.06)
        let engine = CountEngine()

        // End above start while counting down collapses to a single number.
        XCTAssertTrue(startEngine(engine, library: library, isPro: true, start: 3, end: 10, numberGap: 0.5, direction: .down))
        XCTAssertEqual(engine.runEnd, 3)
        XCTAssertEqual(engine.totalNumbers, 1)
        let finished = await waitUntil({ engine.phase == .finished }, timeout: 10)
        XCTAssertTrue(finished)
        XCTAssertEqual(engine.currentNumber, 3)

        // Duration mode with countdown has no fixed end but still steps down.
        XCTAssertTrue(startEngine(engine, library: library, isPro: true, mode: .duration, start: 20, duration: 10, numberGap: 0.5, direction: .down))
        XCTAssertTrue(engine.isDescending)
        XCTAssertEqual(engine.runStart, 20)
        XCTAssertNil(engine.runEnd)
        let stepped = await waitUntil({ engine.currentNumber < 20 }, timeout: 10)
        XCTAssertTrue(stepped, "Duration countdown should move below its start number")
        XCTAssertTrue((0...20).contains(engine.currentNumber))
        engine.stop()
    }

    func testDurationModeUsesTimerAndFraction() async throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        let engine = CountEngine()

        // 10 s is the minimum duration; we only verify the run starts in timer
        // mode with the right limits, then stop it before it completes.
        XCTAssertTrue(startEngine(engine, library: library, isPro: true, mode: .duration, start: 5, end: 999, duration: 10, numberGap: 0.5))
        XCTAssertEqual(engine.runStart, 5)
        XCTAssertNil(engine.runEnd)
        XCTAssertEqual(engine.runDuration, 10)
        XCTAssertNil(engine.totalNumbers)
        XCTAssertNotNil(engine.remainingSeconds)
        XCTAssertLessThanOrEqual(engine.remainingSeconds ?? 0, 10)

        let played = await waitUntil({ engine.elapsed > 0.3 })
        XCTAssertTrue(played)
        if let fraction = engine.fractionComplete {
            XCTAssertGreaterThan(fraction, 0)
            XCTAssertLessThan(fraction, 0.5)
        } else {
            XCTFail("Duration runs should report a progress fraction")
        }
        engine.stop()
        XCTAssertEqual(engine.phase, .idle)
    }

    func testUpdateGapsWhileIdleAndPlayingClampsValues() throws {
        let engine = CountEngine()
        engine.updateGaps(numberGap: 0.1, wordGap: 0.9)
        XCTAssertEqual(engine.numberGap, 0.5, accuracy: 0.0001)
        XCTAssertEqual(engine.wordGap, 0.25, accuracy: 0.0001)
        engine.updateGaps(numberGap: 1.3, wordGap: 0.0)
        XCTAssertEqual(engine.numberGap, 1.3, accuracy: 0.0001)
        XCTAssertEqual(engine.wordGap, 0.0, accuracy: 0.0001)
    }
}
