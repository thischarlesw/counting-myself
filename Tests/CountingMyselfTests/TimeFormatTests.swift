import XCTest
@testable import CountingMyself

final class TimeFormatTests: XCTestCase {
    func testClock() {
        XCTAssertEqual(TimeFormat.clock(0), "0:00")
        XCTAssertEqual(TimeFormat.clock(5), "0:05")
        XCTAssertEqual(TimeFormat.clock(65), "1:05")
        XCTAssertEqual(TimeFormat.clock(754), "12:34")
        XCTAssertEqual(TimeFormat.clock(3_723), "1:02:03")
        XCTAssertEqual(TimeFormat.clock(-10), "0:00")
        XCTAssertEqual(TimeFormat.clock(59.99), "0:59")
    }

    func testLong() {
        XCTAssertEqual(TimeFormat.long(0), "0 sec")
        XCTAssertEqual(TimeFormat.long(45), "45 sec")
        XCTAssertEqual(TimeFormat.long(300), "5 min")
        XCTAssertEqual(TimeFormat.long(1_800), "30 min")
        XCTAssertEqual(TimeFormat.long(3_600), "1 hr")
        XCTAssertEqual(TimeFormat.long(5_400), "1 hr 30 min")
        XCTAssertEqual(TimeFormat.long(28_800), "8 hr")
        XCTAssertEqual(TimeFormat.long(3_661), "1 hr 1 min 1 sec")
    }

    func testCompact() {
        XCTAssertEqual(TimeFormat.compact(45), "45 sec")
        XCTAssertEqual(TimeFormat.compact(300), "5 min")
        XCTAssertEqual(TimeFormat.compact(1_800), "30 min")
        XCTAssertEqual(TimeFormat.compact(3_600), "1 hr")
        XCTAssertEqual(TimeFormat.compact(5_400), "1h 30m")
        XCTAssertEqual(TimeFormat.compact(28_800), "8 hr")
        XCTAssertEqual(TimeFormat.compact(90), "1m 30s")
    }

    func testRoughEstimate() {
        XCTAssertEqual(TimeFormat.roughEstimate(40), "about 40 sec")
        XCTAssertEqual(TimeFormat.roughEstimate(0), "about 1 sec")
        XCTAssertEqual(TimeFormat.roughEstimate(125), "about 2 min")
    }
}
