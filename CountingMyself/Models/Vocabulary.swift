import Foundation

enum WordGroup: String, CaseIterable, Identifiable {
    case digits
    case teens
    case tens
    case scales

    var id: String { rawValue }

    var title: String {
        switch self {
        case .digits: return "Digits"
        case .teens: return "Teens"
        case .tens: return "Tens"
        case .scales: return "Hundreds & Thousands"
        }
    }

    var caption: String {
        switch self {
        case .digits: return "0 – 9"
        case .teens: return "11 – 19"
        case .tens: return "10, 20 … 90"
        case .scales: return "Place words"
        }
    }

    var icon: String {
        switch self {
        case .digits: return "1.circle"
        case .teens: return "textformat.123"
        case .tens: return "10.circle"
        case .scales: return "hundreds.circle"
        }
    }
}

/// One recorded word. `id` doubles as the filename stem on disk.
struct CountingWord: Identifiable, Hashable {
    let id: String
    let display: String
    let spoken: String
    let group: WordGroup
}

/// The English counting vocabulary, the order recordings are requested in, and
/// the rule that turns any number from 1 to 999,999 into a sequence of clips.
enum Vocabulary {
    static let minNumber = 1
    static let maxNumber = 999_999

    static let digitNames = [
        "zero", "one", "two", "three", "four",
        "five", "six", "seven", "eight", "nine"
    ]

    static let teenNames: [Int: String] = [
        11: "eleven", 12: "twelve", 13: "thirteen", 14: "fourteen",
        15: "fifteen", 16: "sixteen", 17: "seventeen", 18: "eighteen", 19: "nineteen"
    ]

    static let tensValues = [10, 20, 30, 40, 50, 60, 70, 80, 90]

    static let tenNames: [Int: String] = [
        10: "ten", 20: "twenty", 30: "thirty", 40: "forty",
        50: "fifty", 60: "sixty", 70: "seventy", 80: "eighty", 90: "ninety"
    ]

    static let digits: [CountingWord] = (0...9).map { value in
        CountingWord(id: "digit_\(value)", display: "\(value)", spoken: digitNames[value], group: .digits)
    }

    static let teens: [CountingWord] = (11...19).map { value in
        CountingWord(id: "teen_\(value)", display: "\(value)", spoken: teenNames[value] ?? "\(value)", group: .teens)
    }

    static let tens: [CountingWord] = tensValues.map { value in
        CountingWord(id: "ten_\(value)", display: "\(value)", spoken: tenNames[value] ?? "\(value)", group: .tens)
    }

    static let scales: [CountingWord] = [
        CountingWord(id: "hundred", display: "100", spoken: "hundred", group: .scales),
        CountingWord(id: "thousand", display: "1,000", spoken: "thousand", group: .scales)
    ]

    /// All 30 words, in the grouped Voice-tab order: single digits, teens, tens,
    /// then the place words hundred and thousand.
    static let all: [CountingWord] = digits + teens + tens + scales

    /// The numeric order used by guided recording launched from the Count tab:
    /// zero through nine, ten, eleven through nineteen, then twenty … ninety,
    /// followed by the place words. Sequential recording therefore moves
    /// 9 → 10 and 19 → 20 instead of jumping to the teens or tens group.
    static let countingOrder: [CountingWord] =
        digits
        + tens.filter { $0.id == "ten_10" }
        + teens
        + tens.filter { $0.id != "ten_10" }
        + scales

    /// Tens + ones ("twenty-one", "ninety-nine") are spoken as one compound
    /// word, so those joins ignore the user's word gap and always crossfade
    /// tightly.
    static let compoundWordGap: Double = 0.0

    static let wordsByID: [String: CountingWord] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func words(in group: WordGroup) -> [CountingWord] {
        all.filter { $0.group == group }
    }

    /// True for the join between a tens word and its following ones digit.
    static func isCompoundPair(previous: String, next: String) -> Bool {
        previous.hasPrefix("ten_") && next.hasPrefix("digit_") && next != "digit_0"
    }

    /// Splits a number into the clip keys that voice it.
    ///
    /// Examples:
    ///   7      -> [digit_7]
    ///   42     -> [ten_40, digit_2]
    ///   999    -> [digit_9, hundred, ten_90, digit_9]
    ///   1005   -> [digit_1, thousand, digit_5]
    ///   999999 -> [digit_9, hundred, ten_90, digit_9, thousand,
    ///              digit_9, hundred, ten_90, digit_9]
    static func tokens(for number: Int) -> [String] {
        guard number >= 0 else { return [] }
        guard number <= maxNumber else { return tokens(for: maxNumber) }
        if number == 0 { return ["digit_0"] }

        var result: [String] = []
        let thousands = number / 1000
        let remainder = number % 1000

        if thousands > 0 {
            appendUnderOneThousand(thousands, to: &result)
            result.append("thousand")
        }
        if remainder > 0 {
            appendUnderOneThousand(remainder, to: &result)
        }
        return result
    }

    private static func appendUnderOneThousand(_ value: Int, to result: inout [String]) {
        let hundreds = value / 100
        let remainder = value % 100

        if hundreds > 0 {
            result.append("digit_\(hundreds)")
            result.append("hundred")
        }

        if remainder >= 20 {
            let tensDigit = remainder / 10 * 10
            result.append("ten_\(tensDigit)")
            let ones = remainder % 10
            if ones > 0 {
                result.append("digit_\(ones)")
            }
        } else if remainder >= 11 {
            result.append("teen_\(remainder)")
        } else if remainder == 10 {
            result.append("ten_10")
        } else if remainder > 0 {
            result.append("digit_\(remainder)")
        }
    }

    /// Human-readable words for a number ("nine hundred ninety-nine").
    static func spokenText(for number: Int) -> String {
        tokens(for: number)
            .compactMap { wordsByID[$0]?.spoken }
            .joined(separator: " ")
    }

    /// Display text with thousands separators ("999,999").
    static func formatted(_ number: Int) -> String {
        let digits = String(number)
        guard digits.count > 3 else { return digits }
        var output = ""
        for (index, character) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                output.append(",")
            }
            output.append(character)
        }
        return output
    }

    /// The clip keys a number needs. Used by tests and for range-aware validation.
    static func requiredKeys(for number: Int) -> [String] {
        tokens(for: number)
    }
}
