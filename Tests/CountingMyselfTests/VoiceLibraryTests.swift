import XCTest
@testable import CountingMyself

@MainActor
final class VoiceLibraryTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        super.setUp()
        root = try! TestAudio.makeTempDirectory(prefix: "library")
    }

    override func tearDown() {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
        root = nil
        super.tearDown()
    }

    func testStartsEmptyAndReportsMissingWordsInGuidedOrder() {
        let library = VoiceLibrary(rootURL: root)
        XCTAssertEqual(library.recordedCount, 0)
        XCTAssertEqual(library.totalCount, 30)
        XCTAssertFalse(library.isComplete)
        XCTAssertEqual(library.missingWords.map(\.id), Vocabulary.all.map(\.id))
        XCTAssertEqual(library.recordedCount(in: .digits), 0)
        XCTAssertFalse(library.contains("digit_0"))
        XCTAssertNil(library.url(forKey: "digit_0"))
    }

    func testCountingOrderGuidedRecordingGoesNineToTen() throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        for key in ["digit_9", "teen_11", "ten_10"] {
            library.remove(key: key)
        }

        XCTAssertEqual(library.missingWordsInCountingOrder.map(\.id), ["digit_9", "ten_10", "teen_11"])
        // Count tab order: 9 → 10, not 9 → 11.
        XCTAssertEqual(library.nextMissingWord(after: "digit_9", in: Vocabulary.countingOrder)?.id, "ten_10")
        XCTAssertEqual(library.nextMissingWord(after: "ten_10", in: Vocabulary.countingOrder)?.id, "teen_11")

        // Voice tab keeps its grouped order (digits, teens, tens).
        XCTAssertEqual(library.missingWords.map(\.id), ["digit_9", "teen_11", "ten_10"])
        XCTAssertEqual(library.nextMissingWord(after: "digit_9", in: Vocabulary.all)?.id, "teen_11")
    }

    func testCountingOrderGuidedRecordingGoesNineteenToTwenty() throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        for key in ["teen_19", "ten_20"] {
            library.remove(key: key)
        }

        XCTAssertEqual(library.missingWordsInCountingOrder.map(\.id), ["teen_19", "ten_20"])
        XCTAssertEqual(library.nextMissingWord(after: "teen_19", in: Vocabulary.countingOrder)?.id, "ten_20")
        XCTAssertEqual(library.nextMissingWord(after: "teen_19", in: Vocabulary.all)?.id, "ten_20")
    }

    func testNextMissingWordWrapsAroundAndReturnsNilWhenComplete() throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        library.remove(key: "digit_2")
        XCTAssertEqual(library.nextMissingWord(after: "thousand", in: Vocabulary.countingOrder)?.id, "digit_2")

        library.removeAll()
        XCTAssertEqual(library.nextMissingWord(after: "thousand", in: Vocabulary.countingOrder)?.id, "digit_0")
        let complete = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(complete, seconds: 0.05)
        XCTAssertNil(complete.nextMissingWord(after: "digit_4", in: Vocabulary.all))
        XCTAssertNil(complete.nextMissingWord(after: "digit_4", in: Vocabulary.countingOrder))
    }

    func testInstallMovesFileIntoRecordingsFolder() throws {
        let library = VoiceLibrary(rootURL: root)
        let source = library.makeTempURL(ext: "m4a")
        try Data([1, 2, 3, 4]).write(to: source)

        let installed = try library.install(from: source, forKey: "digit_4")

        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path), "install should move the take")
        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.path))
        XCTAssertEqual(installed.pathExtension, "m4a")
        XCTAssertEqual(installed.deletingLastPathComponent().lastPathComponent, "Recordings")
        XCTAssertTrue(library.contains("digit_4"))
        XCTAssertEqual(library.recordedCount, 1)
        XCTAssertEqual(library.recordedCount(in: .digits), 1)
        XCTAssertEqual(library.url(forKey: "digit_4"), installed)
        XCTAssertFalse(library.missingWords.contains { $0.id == "digit_4" })
    }

    func testInstallReplacesPreviousTakeAndRemovesOtherFormats() throws {
        let library = VoiceLibrary(rootURL: root)
        let caf = library.recordingsURL.appendingPathComponent("digit_4.caf")
        try Data([0]).write(to: caf)
        library.refresh()
        XCTAssertEqual(library.url(forKey: "digit_4")?.pathExtension, "caf")

        let source = library.makeTempURL(ext: "m4a")
        try Data([1, 2, 3]).write(to: source)
        let installed = try library.install(from: source, forKey: "digit_4")

        XCTAssertEqual(installed.pathExtension, "m4a")
        XCTAssertFalse(FileManager.default.fileExists(atPath: caf.path))
        XCTAssertEqual(library.recordedCount, 1)
        XCTAssertEqual(library.url(forKey: "digit_4")?.pathExtension, "m4a")
    }

    func testInstallRejectsUnknownWord() {
        let library = VoiceLibrary(rootURL: root)
        let source = library.makeTempURL(ext: "m4a")
        try? Data([1]).write(to: source)
        XCTAssertThrowsError(try library.install(from: source, forKey: "not_a_word")) { error in
            guard case VoiceLibraryError.unknownWord(let key) = error else {
                return XCTFail("Unexpected error \(error)")
            }
            XCTAssertEqual(key, "not_a_word")
        }
        XCTAssertEqual(library.recordedCount, 0)
    }

    func testInstallStoresDataForTests() throws {
        let library = VoiceLibrary(rootURL: root)
        let url = try library.install(data: Data([9, 8, 7]), forKey: "thousand", ext: "caf")
        XCTAssertEqual(url.pathExtension, "caf")
        XCTAssertTrue(library.contains("thousand"))
        XCTAssertEqual(library.recordedCount(in: .scales), 1)
    }

    func testRefreshIgnoresUnknownAndUnsupportedFiles() throws {
        let library = VoiceLibrary(rootURL: root)
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("digit_1.caf"))
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("digit_1.wav"))
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("stranger.m4a"))
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("digit_2.txt"))
        library.refresh()

        XCTAssertEqual(library.recordedCount, 1)
        // Format priority is m4a > caf > wav regardless of creation order.
        XCTAssertEqual(library.url(forKey: "digit_1")?.pathExtension, "caf")
    }

    func testRemoveDeletesAllFormatsForKey() throws {
        let library = VoiceLibrary(rootURL: root)
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("ten_20.m4a"))
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("ten_20.wav"))
        try Data([1]).write(to: library.recordingsURL.appendingPathComponent("ten_30.m4a"))
        library.refresh()
        XCTAssertEqual(library.recordedCount, 2)

        library.remove(key: "ten_20")
        XCTAssertFalse(library.contains("ten_20"))
        XCTAssertEqual(library.recordedCount, 1)
        XCTAssertTrue(library.contains("ten_30"))
        XCTAssertEqual(library.recordedCount(in: .tens), 1)
    }

    func testRemoveAllClearsRecordingsAndTemp() throws {
        let library = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(library, seconds: 0.05)
        XCTAssertTrue(library.isComplete)
        let temp = library.makeTempURL()
        try Data([1]).write(to: temp)

        library.removeAll()

        XCTAssertEqual(library.recordedCount, 0)
        XCTAssertFalse(library.isComplete)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertEqual(library.missingWords.count, 30)
    }

    func testMakeTempURLIsUnique() {
        let library = VoiceLibrary(rootURL: root)
        let a = library.makeTempURL(ext: "m4a")
        let b = library.makeTempURL(ext: "m4a")
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.pathExtension, "m4a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.tempURL.path))
    }

    func testFreshLibraryPicksUpExistingRecordings() throws {
        let first = VoiceLibrary(rootURL: root)
        try TestAudio.fillLibrary(first, seconds: 0.05)
        XCTAssertTrue(first.isComplete)

        let second = VoiceLibrary(rootURL: root)
        XCTAssertTrue(second.isComplete)
        XCTAssertEqual(second.recordedCount, 30)
        XCTAssertEqual(second.recordedCount(in: .teens), 9)
        XCTAssertEqual(second.recordedCount(in: .tens), 9)
        XCTAssertEqual(second.recordedCount(in: .scales), 2)
    }
}
