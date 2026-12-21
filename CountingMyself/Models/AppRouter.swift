import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case count
    case voice
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .count: return "Count"
        case .voice: return "Voice"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .count: return "number.circle.fill"
        case .voice: return "mic.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Which order guided recording advances in. The Count tab walks numbers in
/// counting order (9 → 10, 19 → 20); the Voice tab keeps its grouped order.
enum RecorderOrder: String, Hashable {
    case grouped
    case counting

    var words: [CountingWord] {
        switch self {
        case .grouped: return Vocabulary.all
        case .counting: return Vocabulary.countingOrder
        }
    }
}

struct RecorderTarget: Identifiable, Hashable {
    let wordID: String
    let autoAdvance: Bool
    var order: RecorderOrder = .grouped

    var id: String { "\(wordID)-\(autoAdvance ? "guided" : "single")-\(order.rawValue)" }
}

enum RangeField: String, Identifiable {
    case start
    case end

    var id: String { rawValue }
}

/// Shared navigation and sheet state so any screen (and debug launch options)
/// can present the recorder, range editors, duration editor, and paywall.
@MainActor
@Observable
final class AppRouter {
    var tab: AppTab = .count
    var showPaywall = false
    var recordingTarget: RecorderTarget?
    var rangeField: RangeField?
    var showDurationEditor = false
    var showFullscreen = false
    var debugAutoStart = false
}
