import XCTest
@testable import CountingMyself

final class VocabularyTests: XCTestCase {
    func testThirtyUniqueWordsInGuidedOrder() {
        XCTAssertEqual(Vocabulary.all.count, 30)
        XCTAssertEqual(Set(Vocabulary.all.map(\.id)).count, 30)
        XCTAssertEqual(Vocabulary.digits.count, 10)
        XCTAssertEqual(Vocabulary.teens.count, 9)
        XCTAssertEqual(Vocabulary.tens.count, 9)
        XCTAssertEqual(Vocabulary.scales.map(\.spoken), ["hundred", "thousand"])
        XCTAssertEqual(Vocabulary.wordsByID.count, 30)

        // Guided order: digits 0...9, teens 11...19, tens 10,20...90, scales.
        XCTAssertEqual(Vocabulary.all[0].id, "digit_0")
        XCTAssertEqual(Vocabulary.all[9].id, "digit_9")
        XCTAssertEqual(Vocabulary.all[10].id, "teen_11")
        XCTAssertEqual(Vocabulary.all[18].id, "teen_19")
        XCTAssertEqual(Vocabulary.all[19].id, "ten_10")
        XCTAssertEqual(Vocabulary.all[27].id, "ten_90")
        XCTAssertEqual(Vocabulary.all[28].id, "hundred")
        XCTAssertEqual(Vocabulary.all[29].id, "thousand")
    }

    func testCountingOrderWalksNumerically() {
        XCTAssertEqual(Vocabulary.countingOrder.count, 30)
        XCTAssertEqual(Set(Vocabulary.countingOrder.map(\.id)), Set(Vocabulary.all.map(\.id)))

        let ids = Vocabulary.countingOrder.map(\.id)
        XCTAssertEqual(ids[0], "digit_0")
        XCTAssertEqual(ids[9], "digit_9")
        XCTAssertEqual(ids[10], "ten_10")
        XCTAssertEqual(ids[11], "teen_11")
        XCTAssertEqual(ids[19], "teen_19")
        XCTAssertEqual(ids[20], "ten_20")
        XCTAssertEqual(ids[27], "ten_90")
        XCTAssertEqual(ids[28], "hundred")
        XCTAssertEqual(ids[29], "thousand")
    }

    func testCompoundPairs() {
        XCTAssertTrue(Vocabulary.isCompoundPair(previous: "ten_20", next: "digit_1"))
        XCTAssertTrue(Vocabulary.isCompoundPair(previous: "ten_90", next: "digit_9"))
        XCTAssertFalse(Vocabulary.isCompoundPair(previous: "ten_20", next: "digit_0"))
        XCTAssertFalse(Vocabulary.isCompoundPair(previous: "ten_90", next: "thousand"))
        XCTAssertFalse(Vocabulary.isCompoundPair(previous: "digit_9", next: "hundred"))
        XCTAssertFalse(Vocabulary.isCompoundPair(previous: "teen_19", next: "digit_1"))
        XCTAssertEqual(Vocabulary.compoundWordGap, 0)
    }

    func testTokenizationExamples() {
        XCTAssertEqual(Vocabulary.tokens(for: 1), ["digit_1"])
        XCTAssertEqual(Vocabulary.tokens(for: 7), ["digit_7"])
        XCTAssertEqual(Vocabulary.tokens(for: 10), ["ten_10"])
        XCTAssertEqual(Vocabulary.tokens(for: 11), ["teen_11"])
        XCTAssertEqual(Vocabulary.tokens(for: 19), ["teen_19"])
        XCTAssertEqual(Vocabulary.tokens(for: 20), ["ten_20"])
        XCTAssertEqual(Vocabulary.tokens(for: 21), ["ten_20", "digit_1"])
        XCTAssertEqual(Vocabulary.tokens(for: 42), ["ten_40", "digit_2"])
        XCTAssertEqual(Vocabulary.tokens(for: 99), ["ten_90", "digit_9"])
        XCTAssertEqual(Vocabulary.tokens(for: 100), ["digit_1", "hundred"])
        XCTAssertEqual(Vocabulary.tokens(for: 101), ["digit_1", "hundred", "digit_1"])
        XCTAssertEqual(Vocabulary.tokens(for: 110), ["digit_1", "hundred", "ten_10"])
        XCTAssertEqual(Vocabulary.tokens(for: 111), ["digit_1", "hundred", "teen_11"])
        XCTAssertEqual(Vocabulary.tokens(for: 999), ["digit_9", "hundred", "ten_90", "digit_9"])
        XCTAssertEqual(Vocabulary.tokens(for: 1_000), ["digit_1", "thousand"])
        XCTAssertEqual(Vocabulary.tokens(for: 1_005), ["digit_1", "thousand", "digit_5"])
        XCTAssertEqual(Vocabulary.tokens(for: 1_010), ["digit_1", "thousand", "ten_10"])
        XCTAssertEqual(Vocabulary.tokens(for: 1_100), ["digit_1", "thousand", "digit_1", "hundred"])
        XCTAssertEqual(Vocabulary.tokens(for: 9_001), ["digit_9", "thousand", "digit_1"])
        XCTAssertEqual(
            Vocabulary.tokens(for: 999_999),
            ["digit_9", "hundred", "ten_90", "digit_9", "thousand", "digit_9", "hundred", "ten_90", "digit_9"]
        )
    }

    func testEveryNumberInRangeUsesOnlyRecordedWords() {
        let validKeys = Set(Vocabulary.all.map(\.id))
        for number in Vocabulary.minNumber...Vocabulary.maxNumber {
            let tokens = Vocabulary.tokens(for: number)
            XCTAssertFalse(tokens.isEmpty, "No tokens for \(number)")
            for token in tokens {
                XCTAssertTrue(validKeys.contains(token), "Unknown token \(token) for \(number)")
            }
            XCTAssertLessThanOrEqual(tokens.count, 9, "Unexpectedly long token list for \(number)")
        }
    }

    func testNoInvalidTensOrTeensKeys() {
        for number in 1...999 {
            for token in Vocabulary.tokens(for: number) {
                XCTAssertNotEqual(token, "ten_0")
                XCTAssertNotEqual(token, "teen_10")
                if token.hasPrefix("ten_") {
                    let value = Int(token.dropFirst(4)) ?? -1
                    XCTAssertTrue(Vocabulary.tensValues.contains(value), "Bad tens token \(token) for \(number)")
                }
                if token.hasPrefix("teen_") {
                    let value = Int(token.dropFirst(5)) ?? -1
                    XCTAssertTrue((11...19).contains(value), "Bad teen token \(token) for \(number)")
                }
            }
        }
    }

    func testBoundaryClamping() {
        XCTAssertEqual(Vocabulary.tokens(for: 0), ["digit_0"])
        XCTAssertEqual(Vocabulary.tokens(for: -5), [])
        XCTAssertEqual(Vocabulary.tokens(for: 1_000_000), Vocabulary.tokens(for: Vocabulary.maxNumber))
    }

    func testSpokenText() {
        // Words are joined with single spaces; each word is a separate clip.
        XCTAssertEqual(Vocabulary.spokenText(for: 999), "nine hundred ninety nine")
        XCTAssertEqual(Vocabulary.spokenText(for: 42), "forty two")
        XCTAssertEqual(Vocabulary.spokenText(for: 1_005), "one thousand five")
        XCTAssertEqual(Vocabulary.spokenText(for: 12_345), "twelve thousand three hundred forty five")
    }

    func testFormatted() {
        XCTAssertEqual(Vocabulary.formatted(1), "1")
        XCTAssertEqual(Vocabulary.formatted(999), "999")
        XCTAssertEqual(Vocabulary.formatted(1_000), "1,000")
        XCTAssertEqual(Vocabulary.formatted(12_345), "12,345")
        XCTAssertEqual(Vocabulary.formatted(999_999), "999,999")
    }
}
