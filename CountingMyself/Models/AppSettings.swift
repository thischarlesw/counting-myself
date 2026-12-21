import Foundation

enum CountMode: String, CaseIterable, Identifiable {
    case end
    case duration

    var id: String { rawValue }

    var title: String {
        switch self {
        case .end: return "End at"
        case .duration: return "Duration"
        }
    }
}

/// Whether counting climbs toward the end number or counts down to it.
/// Countdown is a Pro feature; the free plan always counts up from 1.
enum CountDirection: String, CaseIterable, Identifiable {
    case up
    case down

    var id: String { rawValue }

    var title: String {
        switch self {
        case .up: return "Up"
        case .down: return "Down"
        }
    }

    var icon: String {
        switch self {
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        }
    }
}

/// User-adjustable preferences, persisted to UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let numberGapRange: ClosedRange<Double> = 0.5...2.0
    static let wordGapRange: ClosedRange<Double> = 0.0...0.25
    static let defaultNumberGap = 0.80
    static let defaultWordGap = 0.05
    static let minDuration: Double = 10
    static let maxDuration: Double = 24 * 3600
    static let defaultEndNumber = 1_000
    static let defaultDuration: Double = 1_800

    var numberGap: Double {
        didSet { persist() }
    }

    var wordGap: Double {
        didSet { persist() }
    }

    var countMode: CountMode {
        didSet { persist() }
    }

    var direction: CountDirection {
        didSet { persist() }
    }

    var startNumber: Int {
        didSet { persist() }
    }

    var endNumber: Int {
        didSet { persist() }
    }

    var durationSeconds: Double {
        didSet { persist() }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isPersisting = false

    private enum Key {
        static let numberGap = "counting.numberGap"
        static let wordGap = "counting.wordGap"
        static let countMode = "counting.countMode"
        static let direction = "counting.direction"
        static let startNumber = "counting.startNumber"
        static let endNumber = "counting.endNumber"
        static let durationSeconds = "counting.durationSeconds"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedNumberGap = defaults.object(forKey: Key.numberGap) as? Double ?? Self.defaultNumberGap
        self.numberGap = min(max(storedNumberGap, Self.numberGapRange.lowerBound), Self.numberGapRange.upperBound)

        let storedWordGap = defaults.object(forKey: Key.wordGap) as? Double ?? Self.defaultWordGap
        self.wordGap = min(max(storedWordGap, Self.wordGapRange.lowerBound), Self.wordGapRange.upperBound)

        self.countMode = CountMode(rawValue: defaults.string(forKey: Key.countMode) ?? "") ?? .end
        let storedDirection = CountDirection(rawValue: defaults.string(forKey: Key.direction) ?? "") ?? .up
        self.direction = storedDirection

        let storedStart = defaults.object(forKey: Key.startNumber) as? Int ?? 1
        let storedEnd = defaults.object(forKey: Key.endNumber) as? Int ?? Self.defaultEndNumber
        let clampedStart = min(max(storedStart, 1), Vocabulary.maxNumber)
        let clampedEnd = min(max(storedEnd, 1), Vocabulary.maxNumber)
        let lower = min(clampedStart, clampedEnd)
        let upper = max(clampedStart, clampedEnd)
        // Keep start/end ordered for the chosen direction (up: start ≤ end,
        // down: start ≥ end).
        if storedDirection == .down {
            self.startNumber = upper
            self.endNumber = lower
        } else {
            self.startNumber = lower
            self.endNumber = upper
        }

        let storedDuration = defaults.object(forKey: Key.durationSeconds) as? Double ?? Self.defaultDuration
        self.durationSeconds = min(max(storedDuration, Self.minDuration), Self.maxDuration)
    }

    private func persist() {
        guard !isPersisting else { return }
        isPersisting = true
        defer { isPersisting = false }
        defaults.set(numberGap, forKey: Key.numberGap)
        defaults.set(wordGap, forKey: Key.wordGap)
        defaults.set(countMode.rawValue, forKey: Key.countMode)
        defaults.set(direction.rawValue, forKey: Key.direction)
        defaults.set(startNumber, forKey: Key.startNumber)
        defaults.set(endNumber, forKey: Key.endNumber)
        defaults.set(durationSeconds, forKey: Key.durationSeconds)
    }

    // MARK: - Validated setters

    func setNumberGap(_ value: Double) {
        let rounded = (value * 20).rounded() / 20
        numberGap = min(max(rounded, Self.numberGapRange.lowerBound), Self.numberGapRange.upperBound)
    }

    func setWordGap(_ value: Double) {
        let rounded = (value * 100).rounded() / 100
        wordGap = min(max(rounded, Self.wordGapRange.lowerBound), Self.wordGapRange.upperBound)
    }

    func setStart(_ value: Int) {
        let clamped = min(max(value, 1), Vocabulary.maxNumber)
        startNumber = clamped
        switch direction {
        case .up:
            if endNumber < clamped { endNumber = clamped }
        case .down:
            if endNumber > clamped { endNumber = clamped }
        }
    }

    func setEnd(_ value: Int) {
        let clamped = min(max(value, 1), Vocabulary.maxNumber)
        endNumber = clamped
        switch direction {
        case .up:
            if startNumber > clamped { startNumber = clamped }
        case .down:
            if startNumber < clamped { startNumber = clamped }
        }
    }

    /// Switches direction and reorders the range if needed, so the start and
    /// end numbers stay valid (e.g. 1 → 1,000 becomes 1,000 → 1 counting down).
    func setDirection(_ newDirection: CountDirection) {
        guard direction != newDirection else { return }
        direction = newDirection
        let needsSwap: Bool
        switch newDirection {
        case .up: needsSwap = startNumber > endNumber
        case .down: needsSwap = startNumber < endNumber
        }
        if needsSwap {
            let oldStart = startNumber
            startNumber = endNumber
            endNumber = oldStart
        }
    }

    func setDuration(_ value: Double) {
        let rounded = value.rounded()
        durationSeconds = min(max(rounded, Self.minDuration), Self.maxDuration)
    }

    func resetPacing() {
        numberGap = Self.defaultNumberGap
        wordGap = Self.defaultWordGap
    }
}
