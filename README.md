# Counting Myself

A SwiftUI iOS app that records your voice saying the 30 words needed to count
(0–9, 11–19, 10–90, "hundred", "thousand") and stitches those clips into spoken
numbers up to 999,999, in your own voice.

## Features

- **Count in your own voice** — digits, teens, tens and place words are
  trimmed, normalised and stitched into gapless phrases. Numbers are rendered a
  few seconds ahead on an `AVAudioPlayerNode`, so background playback keeps
  counting with the screen off (`UIBackgroundModes: audio`, `.playback` audio
  session).
- **Natural timing**
  - *Pause between numbers*: 0.50–2.00 s (default 0.80 s).
  - *Squeeze between words*: 0.00–0.25 s (default 0.05 s, with a 12 ms
    crossfade at the tightest setting).
  - **Silence trimming and click removal at playback time**: every clip is
    trimmed with a 10 ms RMS envelope and normalised to 0.88 peak with a
    maximum +18 dB gain. The onset threshold adapts to the clip's own room
    tone (estimated from the quietest fifth of its windows) and is capped so a
    loud click cannot mask quiet speech, so the pause between pressing Record
    and speaking is cut away even in a noisy room. Speech is kept with 8 ms of
    silent pre-roll, a 20 ms silent tail and 8 ms equal-power fades on the
    speech itself; surrounding room noise is replaced with digital silence.
    Short, isolated bursts (under 40 ms, separated from the word by real
    silence) — such as trackpad, mouse or UI clicks picked up by the
    microphone — are muted before normalisation. This applies to existing,
    sample and newly recorded clips for everyone, Free and Pro, and the
    Recorder's preview plays the same trimmed audio.
  - **Compound numbers flow together**: a tens word followed by a ones digit
    ("twenty-one", "ninety-nine") ignores the word-gap slider and always uses
    the tight crossfade, so there is no unnatural pause inside a compound
    number. Joins like "nine-hundred-ninety-nine" still follow the slider.
- **Recording**
  - **Voice tab** — grouped library (digits, teens, tens, scales) with preview,
    retake, delete, per-word progress and a guided recorder that keeps grouped
    order.
  - **Count tab** — guided sequential recording walks in numeric counting order
    (`0…9, 10, 11…19, 20…90, hundred, thousand`), so recording moves
    **9 → 10** and **19 → 20** instead of jumping between groups.
  - Sample voice fallback fills missing words with iOS text-to-speech.
- **Free plan** — always counts up from 1 until stopped, with banner ads above
  the tab bar.
- **Pro** (`com.countingmyself.pro`, one-time non-consumable, $1.99)
  - Custom start and end numbers (1–999,999).
  - Play for a set duration (10 s – 8 h, with quick presets).
  - **Count down**: switches the range to start → end descending, finishes at
    the end number, with matching progress/remaining time and Now Playing
    metadata. Works with end-number and duration modes.
  - **Fullscreen number-only mode**: a large current number on the night-theme
    background with only a close button and a quiet pause/resume control.
    Supports portrait and landscape; the rest of the app stays portrait-only
    and returns to portrait when fullscreen closes.
  - Banner ads removed.
- **Night themes** — Midnight Blue, Indigo Dusk, Lavender Night and Arctic Glow.

## Build schemes

Open `CountingMyself.xcodeproj` in Xcode 16+ (project format 77, iOS 17.0
target, iPhone only).

| Scheme | Configuration | Product | Notes |
| --- | --- | --- | --- |
| `CountingMyself Free` | Debug / Release | `com.countingmyself.app` | Free app with the Pro in-app purchase. The local `Config/Products.storekit` is attached to the launch/test actions. |
| `CountingMyself Paid` | Debug-Paid / Release-Paid | `com.countingmyself.app.paid` | Direct paid build: compiles with `PRO_BUILD`, ships Pro unlocked from first launch and makes no StoreKit calls. |
| `CountingMyself` | Debug / Release | `com.countingmyself.app` | Development scheme used for the test targets (same binary as Free). |

Command-line examples (simulator):

```sh
# Build the free app
xcodebuild -project CountingMyself.xcodeproj -scheme 'CountingMyself Free' \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

# Build the direct paid app
xcodebuild -project CountingMyself.xcodeproj -scheme 'CountingMyself Paid' \
  -configuration Debug-Paid -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

`Config/Products.storekit` defines the $1.99 non-consumable and is referenced
from the shared schemes. Launching via `simctl` does not attach it, so the
paywall falls back to the "$1.99" display price while running outside Xcode.

## Tests

```sh
# Unit tests (80)
xcodebuild test -project CountingMyself.xcodeproj -scheme CountingMyself \
  -destination 'platform=iOS Simulator,id=<UDID>' \
  -only-testing:CountingMyselfTests

# UI tests (9)
xcodebuild test -project CountingMyself.xcodeproj -scheme CountingMyself \
  -destination 'platform=iOS Simulator,id=<UDID>' \
  -only-testing:CountingMyselfUITests \
  -test-timeouts-enabled YES -maximum-test-execution-time-allowance 240
```

Coverage includes settings persistence and direction/range clamping, audio
trimming, adaptive trimming of steady room tone, isolated trackpad-click
removal (including a loud click next to a quiet voice), trimmed clip previews,
tight compound-word links, headroom scaling,
ascending/free/countdown/duration engine runs, the 30-word vocabulary and
counting order, voice-library install/advance behaviour, the purchase/restore
flow, and UI flows for free counting, paywall (including the fullscreen
feature), Pro range and duration editing, countdown, fullscreen mode and
landscape rotation, themes and the recorder.

`PurchaseManager` talks to StoreKit through a small `StoreClient` protocol. The
app uses `LiveStoreClient`; unit tests inject a scriptable fake because
`SKTestSession` could not save its configuration in this simulator
(`SKInternalErrorDomain Code=3`). A separate test validates the
`Config/Products.storekit` product definition, and the paid build was verified
on the simulator.

## Debug launch arguments (DEBUG builds only)

| Argument | Effect |
| --- | --- |
| `--reset` | Clear defaults and recordings before launch |
| `--sample` | Fill missing words with the sample voice |
| `--pro` | Simulate an unlocked Pro purchase |
| `--tab count\|voice\|settings` | Choose the initial tab |
| `--theme midnight\|indigo\|lavender\|arctic` | Pick a theme |
| `--mode end\|duration` | Range mode |
| `--direction up\|down` | Counting direction |
| `--start <n>` / `--end <n>` | Initial range |
| `--sheet paywall\|rangeStart\|rangeEnd\|duration\|recorder` | Present a sheet on launch |
| `--word <id>` | Word shown in the recorder sheet |
| `--guided` | Guided recorder in counting order |
| `--fullscreen` | Open the fullscreen number-only view (Pro) |
| `--landscape` | Rotate the fullscreen view to landscape |
| `--autostart` | Start counting after launch |

## Project layout

```
CountingMyself/
  Models/        Vocabulary, AppSettings, AppTheme, AppRouter
  Services/      AudioPhraseBuilder, CountEngine, VoiceLibrary, VoiceRecorder,
                 ClipPlayer, SampleVoiceService, PurchaseManager, ThemeManager,
                 OrientationSupport, DebugSupport, Haptics, TimeFormat
  Views/         RootView, CountView, FullscreenCountView, VoiceView,
                 RecorderSheet, PaywallView, SettingsView, Sheets, Components
Config/          Info.plist, Products.storekit, Assets.xcassets
Tests/           CountingMyselfTests, CountingMyselfUITests
```

## Notes and limitations

- Banner ads are a self-contained rotating house-ad placeholder (no third-party
  ad SDK). Swap `BannerAdView`'s body for a real ad network banner while
  keeping the `isPro` gating in `RootView`.
- The sample voice is generated on device with `AVSpeechSynthesizer` and stored
  as CAF files; it is not bundled audio.
- The Paid scheme is a separate bundle id intended for a direct/paid
  distribution variant. Adjust signing, bundle identifiers and pricing before
  shipping.
- Countdown and fullscreen number mode are Pro-only; the free plan always
  counts up from 1 with ads.
- `Config/` contains project configuration only; recordings and settings live
  on the device (Application Support and `UserDefaults`).

## Screenshots

| Free count (idle) | Free count (playing) | Pro countdown (idle) |
| --- | --- | --- |
| ![](.context/screenshots/01-free-count-idle.png) | ![](.context/screenshots/02-free-count-playing.png) | ![](.context/screenshots/04-pro-countdown-idle.png) |

| Pro countdown (playing) | Pro fullscreen | Lavender fullscreen | Fullscreen landscape |
| --- | --- | --- | --- |
| ![](.context/screenshots/05-pro-countdown-playing.png) | ![](.context/screenshots/06-pro-fullscreen.png) | ![](.context/screenshots/06b-pro-fullscreen-lavender.png) | ![](.context/screenshots/16-pro-fullscreen-landscape.png) |

| Voice library | Guided recorder (9) | Paywall |
| --- | --- | --- |
| ![](.context/screenshots/07-voice-complete.png) | ![](.context/screenshots/08-recorder-guided-nine.png) | ![](.context/screenshots/09-paywall.png) |

| Number entry | Duration picker | Settings (lavender) |
| --- | --- | --- |
| ![](.context/screenshots/10-number-entry.png) | ![](.context/screenshots/11-duration-sheet.png) | ![](.context/screenshots/13-settings-lavender-pro.png) |
