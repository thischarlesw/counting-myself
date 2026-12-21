import SwiftUI

/// Pro fullscreen "number-only" view: one large number on a night-theme
/// background, with small, quiet playback and exit controls. Opening it while
/// idle starts counting with the current Pro settings; closing it returns the
/// app to the Count screen.
struct FullscreenCountView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(AppSettings.self) private var settings
    @Environment(PurchaseManager.self) private var purchases
    @Environment(VoiceLibrary.self) private var library
    @Environment(CountEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss

    @State private var startedHere = false

    private var theme: AppTheme { themes.theme }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ThemeBackground(theme: theme)
                    .ignoresSafeArea()

                Text(Vocabulary.formatted(engine.currentNumber))
                    .font(
                        .system(
                            size: min(proxy.size.width * 0.46, proxy.size.height * 0.60),
                            weight: .heavy,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .minimumScaleFactor(0.14)
                    .lineLimit(1)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [theme.textPrimary, theme.textPrimary.opacity(0.86)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .padding(.horizontal, 14)
                    .contentTransition(.numericText(value: Double(engine.currentNumber)))
                    .animation(.snappy(duration: 0.22), value: engine.currentNumber)
                    .accessibilityIdentifier("fullscreenNumberLabel")
                    .accessibilityLabel("Current number")
                    .accessibilityValue("\(engine.currentNumber)")

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            Haptics.selection()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.textPrimary)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                        }
                        .buttonStyle(PressableCardStyle())
                        .accessibilityIdentifier("fullscreenCloseButton")
                        .accessibilityLabel("Exit fullscreen")
                    }

                    Spacer()

                    Button {
                        handlePlaybackTap()
                    } label: {
                        Image(systemName: playbackIcon)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .frame(width: 54, height: 54)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(PressableCardStyle())
                    .opacity(engine.phase == .playing ? 0.62 : 0.9)
                    .accessibilityIdentifier("fullscreenPauseButton")
                    .accessibilityLabel(playbackLabel)
                    .padding(.bottom, 26)
                }
                .padding(.horizontal, 22)
                .padding(.top, 6)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            OrientationSupport.allowLandscape()
            #if DEBUG
            if DebugBootstrap.flag("--landscape") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    OrientationSupport.forceLandscape()
                }
            }
            #endif
            startIfNeeded()
        }
        .onDisappear {
            OrientationSupport.lockPortrait()
            if startedHere {
                engine.stop()
            }
        }
    }

    private var playbackIcon: String {
        switch engine.phase {
        case .playing: return "pause.fill"
        case .paused: return "play.fill"
        case .idle, .finished: return "arrow.counterclockwise"
        }
    }

    private var playbackLabel: String {
        switch engine.phase {
        case .playing: return "Pause counting"
        case .paused: return "Resume counting"
        case .idle, .finished: return "Count again"
        }
    }

    private func startIfNeeded() {
        guard engine.phase == .idle || engine.phase == .finished else { return }
        startedHere = true
        startCounting()
    }

    private func startCounting() {
        let started = engine.start(
            library: library,
            isPro: purchases.isPro,
            mode: settings.countMode,
            startNumber: settings.startNumber,
            endNumber: settings.endNumber,
            duration: settings.durationSeconds,
            numberGap: settings.numberGap,
            wordGap: settings.wordGap,
            direction: settings.direction
        )
        if started {
            Haptics.impact(.medium)
        } else {
            Haptics.notify(.error)
        }
    }

    private func handlePlaybackTap() {
        switch engine.phase {
        case .playing:
            Haptics.impact(.light)
            engine.pause()
        case .paused:
            Haptics.impact(.light)
            engine.resume()
        case .idle, .finished:
            Haptics.impact(.medium)
            startedHere = true
            startCounting()
        }
    }
}
