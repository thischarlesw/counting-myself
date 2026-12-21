import XCTest

final class CountingMyselfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    // MARK: - Free plan

    func testSampleVoiceCompletesLibraryAndFreeCountingStartsAtOne() {
        let app = launch(["--reset", "--sample", "--tab", "voice"])

        // Runtime sample-voice synthesis fills all 30 words.
        let complete = app.staticTexts["All 30 words recorded"]
        XCTAssertTrue(complete.waitForExistence(timeout: 90), "Sample voice should fill the library")
        XCTAssertTrue(element(app, "voiceCompleteCard").exists)

        // Free plan shows a banner ad above the tab bar.
        XCTAssertTrue(element(app, "bannerAd").waitForExistence(timeout: 5))

        // Go to Count from the complete card.
        app.buttons["goToCountButton"].tap()

        let numberLabel = element(app, "currentNumberLabel")
        XCTAssertTrue(numberLabel.waitForExistence(timeout: 5))
        XCTAssertEqual(numberLabel.value as? String, "1")

        // Count tab uses the ad banner as well and offers the Pro unlock.
        XCTAssertTrue(element(app, "bannerAd").exists)
        XCTAssertTrue(app.buttons["unlockButton"].exists)
        XCTAssertFalse(element(app, "proBadge").exists)
        XCTAssertFalse(element(app, "rangeStartButton").exists)
        XCTAssertEqual(app.buttons["fullscreenButton"].label, "Unlock fullscreen number mode")
        XCTAssertFalse(app.buttons["direction_down"].exists)

        let startStop = app.buttons["startStopButton"]
        XCTAssertTrue(startStop.exists)
        XCTAssertEqual(startStop.label, "Start Counting")
        startStop.tap()

        // Playing: pause button appears and the number advances past 1.
        let pause = app.buttons["pauseResumeButton"]
        XCTAssertTrue(pause.waitForExistence(timeout: 8), "Counting should start playing")
        XCTAssertEqual(app.buttons["startStopButton"].label, "Stop Counting")

        let advanced = NSPredicate(format: "value != '1'")
        expectation(for: advanced, evaluatedWith: numberLabel)
        waitForExpectations(timeout: 15)

        // Stop returns to idle at 1.
        app.buttons["startStopButton"].tap()
        XCTAssertTrue(app.buttons["startStopButton"].waitForExistence(timeout: 5))
        let idle = NSPredicate(format: "label == 'Start Counting'")
        expectation(for: idle, evaluatedWith: app.buttons["startStopButton"])
        waitForExpectations(timeout: 8)
        XCTAssertFalse(pause.exists)
        XCTAssertEqual(element(app, "currentNumberLabel").value as? String, "1")
    }

    func testInvalidRecorderStatesAndFreePlayButtonNeedsSamples() {
        let app = launch(["--reset", "--tab", "count"])

        // No recordings yet: primary action invites recording, not counting.
        let startStop = app.buttons["startStopButton"]
        XCTAssertTrue(startStop.waitForExistence(timeout: 5))
        XCTAssertEqual(startStop.label, "Record Your Voice")
        XCTAssertTrue(app.staticTexts["Record your voice to get started"].exists)
        startStop.tap()

        // Tapping opens the guided recorder for the first missing word.
        let wordLabel = element(app, "recorderWordLabel")
        XCTAssertTrue(wordLabel.waitForExistence(timeout: 6))
        XCTAssertEqual(wordLabel.label, "Zero")
        app.buttons["closeRecorderButton"].tap()
        XCTAssertTrue(startStop.waitForExistence(timeout: 5))
    }

    // MARK: - Paywall

    func testPaywallOpensFromFreeCountAndFromSettings() {
        let app = launch(["--reset", "--tab", "count"])

        let unlock = app.buttons["unlockRangeButton"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        unlock.tap()

        XCTAssertTrue(app.staticTexts["Counting Myself Pro"].waitForExistence(timeout: 5))
        // Fullscreen number mode is listed as a Pro feature, including that it
        // works in landscape.
        XCTAssertTrue(app.staticTexts["Fullscreen number mode"].exists)
        XCTAssertTrue(
            app.staticTexts["Just the number, big and calm — in portrait or landscape."].exists
        )
        let purchase = app.buttons["purchaseButton"]
        XCTAssertTrue(purchase.exists)
        XCTAssertTrue(purchase.label.contains("Unlock for"))
        XCTAssertTrue(app.buttons["restoreButton"].exists)
        XCTAssertFalse(element(app, "paywallMessage").exists, "No error should be shown before a purchase attempt")

        app.buttons["paywallCloseButton"].tap()
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))

        // Settings entry point.
        app.buttons["tab_settings"].tap()
        let settingsUnlock = app.buttons["settingsUnlockButton"]
        XCTAssertTrue(settingsUnlock.waitForExistence(timeout: 5))
        settingsUnlock.tap()
        XCTAssertTrue(app.staticTexts["Counting Myself Pro"].waitForExistence(timeout: 5))
        app.buttons["paywallCloseButton"].tap()
        XCTAssertTrue(settingsUnlock.waitForExistence(timeout: 5))
    }

    // MARK: - Pro

    func testProUnlocksRangeEditingDurationAndRemovesAds() {
        let app = launch(["--reset", "--sample", "--pro", "--tab", "count"])

        // Sample generation runs in the background; the Pro badge is immediate.
        XCTAssertTrue(element(app, "proBadge").waitForExistence(timeout: 8))
        XCTAssertFalse(element(app, "bannerAd").exists)
        XCTAssertFalse(app.buttons["unlockButton"].exists)

        let startStop = app.buttons["startStopButton"]
        XCTAssertTrue(startStop.waitForExistence(timeout: 5))
        let readyToCount = NSPredicate(format: "label == 'Start Counting'")
        expectation(for: readyToCount, evaluatedWith: startStop)
        waitForExpectations(timeout: 90)

        // End mode is the default; edit the start number with the custom keypad.
        let rangeStart = app.buttons["rangeStartButton"]
        XCTAssertTrue(rangeStart.exists)
        XCTAssertEqual(rangeStart.label, "START: 1")
        rangeStart.tap()

        let display = element(app, "numberEntryDisplay")
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        XCTAssertEqual(display.label, "Start number: 1")

        app.buttons["keypad_clear"].tap()
        app.buttons["keypad_4"].tap()
        app.buttons["keypad_2"].tap()
        XCTAssertEqual(display.label, "Start number: 42")
        app.buttons["numberEntrySaveButton"].tap()

        XCTAssertTrue(rangeStart.waitForExistence(timeout: 5))
        XCTAssertEqual(rangeStart.label, "START: 42")

        // Invalid entry disables saving and explains the limit.
        app.buttons["rangeEndButton"].tap()
        XCTAssertTrue(display.waitForExistence(timeout: 5))
        app.buttons["keypad_clear"].tap()
        app.buttons["keypad_0"].tap()
        XCTAssertEqual(element(app, "numberEntryHint").label, "The lowest number is 1.")
        XCTAssertFalse(app.buttons["numberEntrySaveButton"].isEnabled)
        app.buttons["keypad_delete"].tap()
        app.buttons["keypad_1"].tap()
        app.buttons["keypad_0"].tap()
        app.buttons["keypad_0"].tap()
        app.buttons["keypad_0"].tap()
        XCTAssertEqual(display.label, "End number: 1,000")
        app.buttons["numberEntrySaveButton"].tap()
        XCTAssertTrue(rangeStart.waitForExistence(timeout: 5))
        // End 1,000 is fine and start stays at 42.
        XCTAssertEqual(app.buttons["rangeStartButton"].label, "START: 42")

        // Countdown is Pro-only: switching direction swaps the range so it
        // stays valid, and switching back restores it.
        let down = app.buttons["direction_down"]
        XCTAssertTrue(down.exists)
        down.tap()
        XCTAssertTrue(app.buttons["rangeStartButton"].label == "START: 1,000", "Got \(app.buttons["rangeStartButton"].label)")
        XCTAssertEqual(app.buttons["rangeEndButton"].label, "END: 42")
        XCTAssertTrue(down.isSelected)
        app.buttons["direction_up"].tap()
        XCTAssertTrue(app.buttons["rangeStartButton"].label == "START: 42", "Got \(app.buttons["rangeStartButton"].label)")
        XCTAssertEqual(app.buttons["rangeEndButton"].label, "END: 1,000")

        // Switch to duration mode and pick the 5 min preset.
        app.buttons["mode_duration"].tap()
        let durationButton = app.buttons["durationButton"]
        XCTAssertTrue(durationButton.waitForExistence(timeout: 5))
        durationButton.tap()
        XCTAssertTrue(app.buttons["durationPreset_5min"].waitForExistence(timeout: 5))
        app.buttons["durationPreset_5min"].tap()
        XCTAssertEqual(element(app, "durationSummaryLabel").label, "5 min")
        app.buttons["durationSaveButton"].tap()
        XCTAssertTrue(durationButton.waitForExistence(timeout: 5))
        XCTAssertTrue(durationButton.label.contains("5 min"), "Got \(durationButton.label)")

        // Start the timer run with the sample voice and see it playing.
        startStop.tap()
        XCTAssertTrue(app.buttons["pauseResumeButton"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.buttons["startStopButton"].label, "Stop Counting")
        app.buttons["startStopButton"].tap()
        XCTAssertTrue(app.buttons["pauseResumeButton"].waitForNonExistence(timeout: 6))

        // Fullscreen number-only mode is Pro too, and is reachable from the
        // Count screen controls.
        let fullscreen = app.buttons["fullscreenButton"]
        XCTAssertTrue(fullscreen.exists)
        XCTAssertEqual(fullscreen.label, "Fullscreen number mode")
    }

    func testProCountdownAndFullscreenNumberMode() {
        let app = launch([
            "--reset", "--sample", "--pro", "--tab", "count",
            "--direction", "down", "--start", "12", "--end", "10"
        ])

        let startStop = app.buttons["startStopButton"]
        XCTAssertTrue(startStop.waitForExistence(timeout: 8))
        let readyToCount = NSPredicate(format: "label == 'Start Counting'")
        expectation(for: readyToCount, evaluatedWith: startStop)
        waitForExpectations(timeout: 90)

        // The plan is a countdown from 12 to 10.
        XCTAssertEqual(app.buttons["rangeStartButton"].label, "START: 12")
        XCTAssertEqual(app.buttons["rangeEndButton"].label, "END: 10")
        XCTAssertTrue(app.buttons["direction_down"].isSelected)
        let numberLabel = element(app, "currentNumberLabel")
        XCTAssertEqual(numberLabel.value as? String, "12")

        // Open fullscreen: counting starts on its own, only the big number and
        // quiet controls are shown, and the number steps down.
        app.buttons["fullscreenButton"].tap()
        let fullscreenNumber = element(app, "fullscreenNumberLabel")
        XCTAssertTrue(fullscreenNumber.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["fullscreenCloseButton"].exists)
        let pause = app.buttons["fullscreenPauseButton"]
        XCTAssertTrue(pause.exists)
        XCTAssertEqual(pause.label, "Pause counting")
        let steppedDown = NSPredicate(format: "value == '11' OR value == '10'")
        expectation(for: steppedDown, evaluatedWith: fullscreenNumber)
        waitForExpectations(timeout: 15)

        // Pause and resume from fullscreen.
        pause.tap()
        XCTAssertTrue(app.buttons["fullscreenPauseButton"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["fullscreenPauseButton"].label, "Resume counting")
        app.buttons["fullscreenPauseButton"].tap()
        XCTAssertEqual(app.buttons["fullscreenPauseButton"].label, "Pause counting")

        // Leaving fullscreen returns to the Count tab and stops the run that
        // fullscreen started.
        app.buttons["fullscreenCloseButton"].tap()
        XCTAssertTrue(startStop.waitForExistence(timeout: 5))
        XCTAssertEqual(startStop.label, "Start Counting")
        XCTAssertEqual(element(app, "currentNumberLabel").value as? String, "12")

        // A countdown on the main screen steps down and stops after 10.
        startStop.tap()
        XCTAssertTrue(app.buttons["pauseResumeButton"].waitForExistence(timeout: 10))
        let countdown = NSPredicate(format: "value == '11' OR value == '10'")
        expectation(for: countdown, evaluatedWith: numberLabel)
        waitForExpectations(timeout: 15)
        let finished = NSPredicate(format: "label == 'Count Again'")
        expectation(for: finished, evaluatedWith: startStop)
        waitForExpectations(timeout: 20)
        XCTAssertEqual(element(app, "currentNumberLabel").value as? String, "10")
    }

    func testFullscreenRotatesToLandscapeAndBackToPortrait() {
        addTeardownBlock {
            XCUIDevice.shared.orientation = .portrait
        }
        let app = launch([
            "--reset", "--sample", "--pro", "--tab", "count",
            "--start", "12", "--end", "10", "--fullscreen"
        ])

        let number = element(app, "fullscreenNumberLabel")
        XCTAssertTrue(number.waitForExistence(timeout: 30))
        let window = app.windows.firstMatch

        // Fullscreen follows the device into landscape.
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = NSPredicate { _, _ in window.frame.width > window.frame.height }
        expectation(for: landscape, evaluatedWith: window)
        waitForExpectations(timeout: 12)
        XCTAssertTrue(number.exists)
        XCTAssertTrue(app.buttons["fullscreenCloseButton"].isHittable)

        // Closing fullscreen locks the rest of the app back to portrait, even
        // though the device is still held sideways.
        app.buttons["fullscreenCloseButton"].tap()
        XCTAssertTrue(app.buttons["startStopButton"].waitForExistence(timeout: 8))
        let portrait = NSPredicate { _, _ in window.frame.width < window.frame.height }
        expectation(for: portrait, evaluatedWith: window)
        waitForExpectations(timeout: 12)
        XCTAssertEqual(app.buttons["startStopButton"].label, "Start Counting")
    }

    // MARK: - Themes

    func testThemeSelectionInSettings() {
        let app = launch(["--reset", "--tab", "settings"])

        let lavender = app.buttons["themeCard_lavender"]
        XCTAssertTrue(lavender.waitForExistence(timeout: 5))
        let midnight = app.buttons["themeCard_midnight"]
        XCTAssertTrue(midnight.isSelected, "Midnight is the default theme")
        XCTAssertFalse(lavender.isSelected)

        lavender.tap()
        XCTAssertTrue(lavender.isSelected)
        XCTAssertFalse(midnight.isSelected)

        app.buttons["themeCard_arctic"].tap()
        XCTAssertTrue(app.buttons["themeCard_arctic"].isSelected)
        XCTAssertFalse(lavender.isSelected)

        // Pro card in settings opens the paywall; recordings card shows 0 of 30.
        XCTAssertTrue(app.staticTexts["0 of 30 words recorded"].exists)
        let erase = app.buttons["eraseRecordingsButton"]
        XCTAssertTrue(erase.exists)
        XCTAssertFalse(erase.isEnabled)
    }

    // MARK: - Recorder sheet

    func testWordCardOpensRecorderSheet() {
        let app = launch(["--reset", "--tab", "voice"])

        let card = app.buttons["wordCard_digit_0"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()

        let wordLabel = element(app, "recorderWordLabel")
        XCTAssertTrue(wordLabel.waitForExistence(timeout: 6))
        XCTAssertEqual(wordLabel.label, "Zero")
        XCTAssertTrue(app.buttons["recordButton"].exists)
        XCTAssertFalse(app.buttons["previewExistingButton"].exists)
        XCTAssertEqual(element(app, "recorderProgressLabel").label, "0 of 30 recorded")

        app.buttons["closeRecorderButton"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testRecorderSheetCanBeLaunchedDirectlyForExistingWord() {
        let app = launch(["--reset", "--sample", "--tab", "voice", "--sheet", "recorder", "--word", "digit_4"])

        let wordLabel = element(app, "recorderWordLabel")
        XCTAssertTrue(wordLabel.waitForExistence(timeout: 90))
        XCTAssertEqual(wordLabel.label, "Four")
        XCTAssertTrue(app.buttons["recordButton"].exists)
        app.buttons["closeRecorderButton"].tap()
        XCTAssertTrue(app.staticTexts["All 30 words recorded"].waitForExistence(timeout: 10))
    }
}
