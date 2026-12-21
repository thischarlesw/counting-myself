import Foundation

/// Stores one short recording per vocabulary word on disk.
///
/// Folder layout (Application Support/CountingMyself):
///   Recordings/digit_0.m4a ... thousand.m4a   (or .caf for sample-voice clips)
///   Temp/take-<uuid>.m4a                      (unsaved recording takes)
@MainActor
@Observable
final class VoiceLibrary {
    struct Clip: Equatable {
        let key: String
        let url: URL
        let modified: Date
    }

    static let supportedExtensions = ["m4a", "caf", "wav"]

    private(set) var clips: [String: Clip] = [:]

    @ObservationIgnored private let fileManager: FileManager
    let rootURL: URL
    let recordingsURL: URL
    let tempURL: URL

    init(rootURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let base: URL
        if let rootURL {
            base = rootURL
        } else {
            let support = (try? fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )) ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            base = support.appendingPathComponent("CountingMyself", isDirectory: true)
        }
        self.rootURL = base
        self.recordingsURL = base.appendingPathComponent("Recordings", isDirectory: true)
        self.tempURL = base.appendingPathComponent("Temp", isDirectory: true)

        try? fileManager.createDirectory(at: recordingsURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: tempURL, withIntermediateDirectories: true)
        refresh()
    }

    // MARK: - Queries

    var totalCount: Int { Vocabulary.all.count }
    var recordedCount: Int { clips.count }
    var isComplete: Bool { clips.count == Vocabulary.all.count }

    /// Missing words in grouped Voice-tab order (digits, teens, tens, scales).
    var missingWords: [CountingWord] {
        Vocabulary.all.filter { clips[$0.id] == nil }
    }

    /// Missing words in numeric counting order (0…9, 10, 11…19, 20…90, scales).
    var missingWordsInCountingOrder: [CountingWord] {
        Vocabulary.countingOrder.filter { clips[$0.id] == nil }
    }

    /// The next word to record after `key`, following `order`. Wraps around so
    /// a word left missing earlier in the list is never skipped.
    func nextMissingWord(after key: String, in order: [CountingWord]) -> CountingWord? {
        guard let index = order.firstIndex(where: { $0.id == key }) else {
            return order.first { clips[$0.id] == nil }
        }
        let later = order[order.index(after: index)...]
        if let next = later.first(where: { clips[$0.id] == nil }) {
            return next
        }
        return order[..<index].first { clips[$0.id] == nil }
    }

    func contains(_ key: String) -> Bool {
        clips[key] != nil
    }

    func url(forKey key: String) -> URL? {
        clips[key]?.url
    }

    func recordedCount(in group: WordGroup) -> Int {
        Vocabulary.words(in: group).reduce(0) { $0 + (clips[$1.id] == nil ? 0 : 1) }
    }

    // MARK: - Mutations

    /// Rebuilds the in-memory index from the recordings folder.
    func refresh() {
        guard let urls = try? fileManager.contentsOfDirectory(
            at: recordingsURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            clips = [:]
            return
        }

        var found: [String: Clip] = [:]
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard Self.supportedExtensions.contains(ext) else { continue }
            let key = url.deletingPathExtension().lastPathComponent
            guard Vocabulary.wordsByID[key] != nil else { continue }

            // Prefer a user's .m4a over other formats if duplicates ever exist.
            let priority = Self.supportedExtensions.firstIndex(of: ext) ?? Int.max
            let existingPriority = found[key].flatMap { Self.supportedExtensions.firstIndex(of: $0.url.pathExtension.lowercased()) } ?? Int.max
            guard priority < existingPriority else { continue }

            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            found[key] = Clip(key: key, url: url, modified: modified)
        }
        clips = found
    }

    /// Moves a finished recording into the library, replacing any previous take
    /// for that word. Returns the installed location.
    @discardableResult
    func install(from source: URL, forKey key: String) throws -> URL {
        guard Vocabulary.wordsByID[key] != nil else {
            throw VoiceLibraryError.unknownWord(key)
        }
        try fileManager.createDirectory(at: recordingsURL, withIntermediateDirectories: true)

        let ext = source.pathExtension.isEmpty ? "m4a" : source.pathExtension.lowercased()
        let destination = recordingsURL.appendingPathComponent("\(key).\(ext)")

        for existing in Self.supportedExtensions {
            let candidate = recordingsURL.appendingPathComponent("\(key).\(existing)")
            if candidate != destination {
                try? fileManager.removeItem(at: candidate)
            }
        }
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: source, to: destination)
        refresh()
        return destination
    }

    func remove(key: String) {
        for ext in Self.supportedExtensions {
            try? fileManager.removeItem(at: recordingsURL.appendingPathComponent("\(key).\(ext)"))
        }
        refresh()
    }

    func removeAll() {
        if let urls = try? fileManager.contentsOfDirectory(at: recordingsURL, includingPropertiesForKeys: nil) {
            for url in urls {
                try? fileManager.removeItem(at: url)
            }
        }
        if let urls = try? fileManager.contentsOfDirectory(at: tempURL, includingPropertiesForKeys: nil) {
            for url in urls {
                try? fileManager.removeItem(at: url)
            }
        }
        refresh()
    }

    /// A unique, not-yet-created destination for a new recording take.
    func makeTempURL(ext: String = "m4a") -> URL {
        try? fileManager.createDirectory(at: tempURL, withIntermediateDirectories: true)
        return tempURL.appendingPathComponent("take-\(UUID().uuidString).\(ext)")
    }

    /// Writes raw audio data into the recordings folder under `key` (used by
    /// tests and any future file-import feature).
    @discardableResult
    func install(data: Data, forKey key: String, ext: String = "caf") throws -> URL {
        let temp = makeTempURL(ext: ext)
        try data.write(to: temp, options: .atomic)
        return try install(from: temp, forKey: key)
    }
}

enum VoiceLibraryError: LocalizedError {
    case unknownWord(String)

    var errorDescription: String? {
        switch self {
        case .unknownWord(let key): return "Unknown word: \(key)"
        }
    }
}
