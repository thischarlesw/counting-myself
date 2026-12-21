import XCTest
@testable import CountingMyself

@MainActor
final class AppSettingsTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "counting-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testDefaults() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.numberGap, 0.80, accuracy: 0.0001)
        XCTAssertEqual(settings.wordGap, 0.05, accuracy: 0.0001)
        XCTAssertEqual(settings.countMode, .end)
        XCTAssertEqual(settings.direction, .up)
        XCTAssertEqual(settings.startNumber, 1)
        XCTAssertEqual(settings.endNumber, 1_000)
        XCTAssertEqual(settings.durationSeconds, 1_800, accuracy: 0.0001)
    }

    func testGapClampingAndRounding() {
        let settings = AppSettings(defaults: defaults)
        settings.setNumberGap(0.2)
        XCTAssertEqual(settings.numberGap, 0.5, accuracy: 0.0001)
        settings.setNumberGap(9.0)
        XCTAssertEqual(settings.numberGap, 2.0, accuracy: 0.0001)
        settings.setNumberGap(0.83)
        XCTAssertEqual(settings.numberGap, 0.85, accuracy: 0.0001)

        settings.setWordGap(-1)
        XCTAssertEqual(settings.wordGap, 0.0, accuracy: 0.0001)
        settings.setWordGap(1.0)
        XCTAssertEqual(settings.wordGap, 0.25, accuracy: 0.0001)
        settings.setWordGap(0.073)
        XCTAssertEqual(settings.wordGap, 0.07, accuracy: 0.0001)
    }

    func testRangeValidation() {
        let settings = AppSettings(defaults: defaults)
        settings.setStart(42)
        settings.setEnd(500)
        XCTAssertEqual(settings.startNumber, 42)
        XCTAssertEqual(settings.endNumber, 500)

        // End below start pulls start down; start above end raises end.
        settings.setEnd(10)
        XCTAssertEqual(settings.endNumber, 10)
        XCTAssertEqual(settings.startNumber, 10)

        settings.setStart(100)
        XCTAssertEqual(settings.startNumber, 100)
        XCTAssertEqual(settings.endNumber, 100)

        settings.setStart(5_000_000)
        XCTAssertEqual(settings.startNumber, Vocabulary.maxNumber)
        XCTAssertEqual(settings.endNumber, Vocabulary.maxNumber)

        settings.setEnd(-5)
        XCTAssertEqual(settings.endNumber, 1)
        XCTAssertEqual(settings.startNumber, 1)
    }

    func testCountdownReordersRangeAndPersists() {
        let settings = AppSettings(defaults: defaults)
        settings.setStart(10)
        settings.setEnd(50)

        // Switching to down swaps start and end so the countdown is valid.
        settings.setDirection(.down)
        XCTAssertEqual(settings.direction, .down)
        XCTAssertEqual(settings.startNumber, 50)
        XCTAssertEqual(settings.endNumber, 10)

        // While counting down, end above start pulls start up; start below end
        // lowers end.
        settings.setEnd(80)
        XCTAssertEqual(settings.endNumber, 80)
        XCTAssertEqual(settings.startNumber, 80)
        settings.setEnd(20)
        XCTAssertEqual(settings.startNumber, 80)
        XCTAssertEqual(settings.endNumber, 20)
        settings.setStart(5)
        XCTAssertEqual(settings.startNumber, 5)
        XCTAssertEqual(settings.endNumber, 5)

        settings.setStart(900)
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.direction, .down)
        XCTAssertEqual(reloaded.startNumber, 900)
        XCTAssertEqual(reloaded.endNumber, 5)

        // Switching back to up swaps them again.
        settings.setDirection(.up)
        XCTAssertEqual(settings.startNumber, 5)
        XCTAssertEqual(settings.endNumber, 900)
    }

    func testDurationValidation() {
        let settings = AppSettings(defaults: defaults)
        settings.setDuration(2)
        XCTAssertEqual(settings.durationSeconds, AppSettings.minDuration, accuracy: 0.001)
        settings.setDuration(999_999)
        XCTAssertEqual(settings.durationSeconds, AppSettings.maxDuration, accuracy: 0.001)
        settings.setDuration(754.4)
        XCTAssertEqual(settings.durationSeconds, 754, accuracy: 0.001)
    }

    func testResetPacing() {
        let settings = AppSettings(defaults: defaults)
        settings.setNumberGap(1.4)
        settings.setWordGap(0.2)
        settings.resetPacing()
        XCTAssertEqual(settings.numberGap, AppSettings.defaultNumberGap, accuracy: 0.0001)
        XCTAssertEqual(settings.wordGap, AppSettings.defaultWordGap, accuracy: 0.0001)
    }

    func testPersistence() {
        let first = AppSettings(defaults: defaults)
        first.setNumberGap(1.25)
        first.setWordGap(0.10)
        first.setStart(42)
        first.setEnd(900)
        first.setDuration(600)
        first.countMode = .duration

        let second = AppSettings(defaults: defaults)
        XCTAssertEqual(second.numberGap, 1.25, accuracy: 0.0001)
        XCTAssertEqual(second.wordGap, 0.10, accuracy: 0.0001)
        XCTAssertEqual(second.startNumber, 42)
        XCTAssertEqual(second.endNumber, 900)
        XCTAssertEqual(second.durationSeconds, 600, accuracy: 0.0001)
        XCTAssertEqual(second.countMode, .duration)
    }

    func testOutOfRangeStoredValuesAreClampedOnLoad() {
        defaults.set(99.0, forKey: "counting.numberGap")
        defaults.set(-4.0, forKey: "counting.wordGap")
        defaults.set(0, forKey: "counting.startNumber")
        defaults.set(5_000_000, forKey: "counting.endNumber")
        defaults.set(1.0, forKey: "counting.durationSeconds")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.numberGap, 2.0, accuracy: 0.0001)
        XCTAssertEqual(settings.wordGap, 0.0, accuracy: 0.0001)
        XCTAssertEqual(settings.startNumber, 1)
        XCTAssertEqual(settings.endNumber, Vocabulary.maxNumber)
        XCTAssertEqual(settings.durationSeconds, AppSettings.minDuration, accuracy: 0.001)
    }

    func testThemeSelectionPersistsAndFallsBack() {
        let themes = ThemeManager(defaults: defaults)
        XCTAssertEqual(themes.theme.id, "midnight")
        themes.select("lavender")
        XCTAssertEqual(themes.theme.id, "lavender")

        let reloaded = ThemeManager(defaults: defaults)
        XCTAssertEqual(reloaded.themeID, "lavender")

        defaults.set("does-not-exist", forKey: "counting.themeID")
        let fallback = ThemeManager(defaults: defaults)
        XCTAssertEqual(fallback.themeID, "midnight")
    }

    func testFourThemesAvailable() {
        XCTAssertEqual(AppTheme.all.count, 4)
        XCTAssertEqual(Set(AppTheme.all.map(\.id)), ["midnight", "indigo", "lavender", "arctic"])
    }
}
