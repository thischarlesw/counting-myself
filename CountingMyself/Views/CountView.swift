import SwiftUI

struct CountView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(AppSettings.self) private var settings
    @Environment(PurchaseManager.self) private var purchases
    @Environment(VoiceLibrary.self) private var library
    @Environment(CountEngine.self) private var engine
    @Environment(AppRouter.self) private var router

    private var theme: AppTheme { themes.theme }

    private struct Plan {
        let start: Int
        let end: Int?
        let duration: TimeInterval?
        let isFree: Bool
        let direction: CountDirection
    }

    /// What the next "Start" will do, based on the current settings and plan.
    private var configuredPlan: Plan {
        if purchases.isPro {
            switch settings.countMode {
            case .end:
                return Plan(
                    start: settings.startNumber,
                    end: settings.endNumber,
                    duration: nil,
                    isFree: false,
                    direction: settings.direction
                )
            case .duration:
                return Plan(
                    start: settings.startNumber,
                    end: nil,
                    duration: settings.durationSeconds,
                    isFree: false,
                    direction: settings.direction
                )
            }
        }
        return Plan(start: Vocabulary.minNumber, end: nil, duration: nil, isFree: true, direction: .up)
    }

    /// The plan for the active/finished run, or the configured plan while idle.
    private var activePlan: Plan {
        if engine.phase == .idle {
            return configuredPlan
        }
        return Plan(
            start: engine.runStart,
            end: engine.runEnd,
            duration: engine.runDuration,
            isFree: engine.runEnd == nil && engine.runDuration == nil,
            direction: engine.runDirection
        )
    }

    private var displayedNumber: Int {
        engine.phase == .idle ? configuredPlan.start : engine.currentNumber
    }

    private var displayFraction: Double? {
        if engine.phase == .idle {
            return (configuredPlan.end != nil || configuredPlan.duration != nil) ? 0 : nil
        }
        return engine.fractionComplete
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                heroCard
                controls
                rangeCard
                pacingCard
                footerNote
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 22)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                EyebrowLabel(text: "Counting Myself", color: theme.textSecondary)
                Text(greeting)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            if purchases.isPro {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("PRO")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                }
                .foregroundStyle(theme.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(theme.accentGradient))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                .accessibilityIdentifier("proBadge")
                .accessibilityLabel("Pro unlocked")
            } else {
                Button {
                    Haptics.impact(.light)
                    router.showPaywall = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("Unlock")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("unlockButton")
                .accessibilityLabel("Unlock Pro")
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Counting into the night"
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                EqualizerBars(
                    active: engine.phase == .playing,
                    tint: theme.accent,
                    idleTint: theme.textSecondary
                )
                EyebrowLabel(
                    text: statusEyebrow,
                    color: engine.phase == .playing ? theme.accent : theme.textSecondary
                )
                Spacer(minLength: 8)
                if let pill = heroPill {
                    GlassPill(text: pill.text, icon: pill.icon, theme: theme, tint: engine.phase == .playing ? theme.accent : nil)
                }
            }

            Text(Vocabulary.formatted(displayedNumber))
                .font(.system(size: 78, weight: .heavy, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.textPrimary, theme.textPrimary.opacity(0.84)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .monospacedDigit()
                .minimumScaleFactor(0.42)
                .lineLimit(1)
                .contentTransition(.numericText(value: Double(displayedNumber)))
                .animation(.snappy(duration: 0.22), value: displayedNumber)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .accessibilityIdentifier("currentNumberLabel")
                .accessibilityLabel("Current number")
                .accessibilityValue("\(displayedNumber)")

            Text(heroSubtitle)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)

            progressArea
                .padding(.top, 18)

            statsRow
                .padding(.top, 16)
        }
        .padding(20)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.115), Color.white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.accent.opacity(engine.phase == .playing ? 0.26 : 0.14), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 150
                        )
                    )
                    .frame(width: 320, height: 230)
                    .offset(y: -10)
                    .blur(radius: 8)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.accentSecondary.opacity(0.14), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 130
                        )
                    )
                    .frame(width: 260, height: 200)
                    .offset(x: 100, y: 90)
                    .blur(radius: 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            theme.accent.opacity(engine.phase == .playing ? 0.5 : 0.26),
                            Color.white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }

    private var statusEyebrow: String {
        switch engine.phase {
        case .idle: return "Ready when you are"
        case .playing: return activePlan.direction == .down ? "Now counting down" : "Now counting"
        case .paused: return "Paused"
        case .finished: return "All done"
        }
    }

    private var heroPill: (text: String, icon: String?)? {
        let plan = activePlan
        if plan.isFree {
            return ("1 → ∞", nil)
        }
        if let end = plan.end {
            let arrow = plan.direction == .down ? "↓" : "→"
            return ("\(Vocabulary.formatted(plan.start)) \(arrow) \(Vocabulary.formatted(end))", nil)
        }
        if let duration = plan.duration {
            return ("\(TimeFormat.compact(duration)) timer", "timer")
        }
        return nil
    }

    private var heroSubtitle: String {
        switch engine.phase {
        case .idle:
            if !library.isComplete {
                return "Record your voice to get started"
            }
            if let end = configuredPlan.end {
                if configuredPlan.direction == .down {
                    return "Counting down from \(Vocabulary.formatted(configuredPlan.start)) to \(Vocabulary.formatted(end)), in your own voice"
                }
                return "From \(Vocabulary.formatted(configuredPlan.start)) to \(Vocabulary.formatted(end)), in your own voice"
            }
            if let duration = configuredPlan.duration {
                if configuredPlan.direction == .down {
                    return "Starts at \(Vocabulary.formatted(configuredPlan.start)) and counts down for \(TimeFormat.long(duration))"
                }
                return "Starts at \(Vocabulary.formatted(configuredPlan.start)) and plays for \(TimeFormat.long(duration))"
            }
            return "Your voice, counting from 1 until you stop"
        case .playing:
            return activePlan.direction == .down ? "Stitched from your recordings, counting down" : "Stitched from your recordings"
        case .paused:
            return "Paused — resume whenever you're ready"
        case .finished:
            return "Finished at \(Vocabulary.formatted(engine.currentNumber))"
        }
    }

    @ViewBuilder
    private var progressArea: some View {
        let plan = activePlan
        if let fraction = displayFraction {
            VStack(spacing: 7) {
                ProgressTrack(fraction: fraction, theme: theme)
                HStack {
                    Text(progressLeadingText(for: plan))
                    Spacer()
                    Text(progressTrailingText(for: plan))
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.textSecondary)
            }
        } else {
            VStack(spacing: 7) {
                IndeterminateTrack(theme: theme, active: engine.phase == .playing)
                HStack {
                    Text("Start 1")
                    Spacer()
                    Text(engine.phase == .playing ? "Counting until you stop" : "Stop whenever you like")
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private func progressLeadingText(for plan: Plan) -> String {
        if plan.end != nil {
            return Vocabulary.formatted(plan.start)
        }
        return "0:00"
    }

    private func progressTrailingText(for plan: Plan) -> String {
        if let end = plan.end {
            return Vocabulary.formatted(end)
        }
        if let duration = plan.duration {
            return TimeFormat.clock(duration)
        }
        return ""
    }

    private var statsRow: some View {
        let middle = middleStat
        let pace = String(format: "%.2f s", engine.hasStarted ? engine.numberGap : settings.numberGap)
        return HStack(spacing: 8) {
            StatColumn(label: "Elapsed", value: TimeFormat.clock(engine.elapsed), theme: theme)
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 1, height: 30)
            StatColumn(label: middle.label, value: middle.value, theme: theme)
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 1, height: 30)
            StatColumn(label: "Pace", value: pace, theme: theme)
        }
    }

    private var middleStat: (label: String, value: String) {
        let plan = activePlan
        if let end = plan.end {
            if engine.phase == .idle {
                let count = plan.direction == .down
                    ? max(0, plan.start - end + 1)
                    : max(0, end - plan.start + 1)
                return ("NUMBERS", Vocabulary.formatted(count))
            }
            if engine.phase == .finished {
                return ("REMAINING", "0:00")
            }
            if let remaining = engine.remainingSeconds {
                return ("REMAINING", "≈" + TimeFormat.clock(remaining))
            }
            return ("REMAINING", "—")
        }
        if let duration = plan.duration {
            let remaining = engine.phase == .idle ? duration : max(0, duration - engine.elapsed)
            return ("REMAINING", TimeFormat.clock(remaining))
        }
        if engine.phase == .idle {
            return ("LIMIT", "∞")
        }
        let counted = engine.isDescending
            ? max(0, engine.runStart - engine.currentNumber + 1)
            : max(0, engine.currentNumber - engine.runStart + 1)
        return ("COUNTED", Vocabulary.formatted(counted))
    }

    // MARK: - Range card

    private var rangeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                EyebrowLabel(text: "Count range", color: theme.textSecondary)
                Spacer(minLength: 8)
                if purchases.isPro {
                    ModeSelector(
                        mode: Binding(
                            get: { settings.countMode },
                            set: { settings.countMode = $0 }
                        ),
                        theme: theme
                    )
                } else {
                    Button {
                        Haptics.impact(.light)
                        router.showPaywall = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("PRO")
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                .tracking(0.6)
                        }
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(theme.accent.opacity(0.3), lineWidth: 1))
                    }
                    .buttonStyle(PressableCardStyle())
                    .accessibilityIdentifier("rangeProButton")
                    .accessibilityLabel("Unlock custom range and timer")
                }
            }

            if purchases.isPro {
                directionRow
                proRangeContent
            } else {
                freeRangeContent
            }
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
    }

    private var directionRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: settings.direction == .down ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(settings.direction == .down ? "Countdown" : "Count up")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    Text(settings.direction == .down ? "High to low" : "Low to high")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            DirectionSelector(
                direction: Binding(
                    get: { settings.direction },
                    set: { newDirection in
                        settings.setDirection(newDirection)
                    }
                ),
                theme: theme
            )
        }
    }

    @ViewBuilder
    private var proRangeContent: some View {
        if settings.countMode == .end {
            HStack(spacing: 10) {
                RangeFieldButton(
                    title: "START",
                    value: Vocabulary.formatted(settings.startNumber),
                    theme: theme
                ) {
                    Haptics.selection()
                    router.rangeField = .start
                }
                .accessibilityIdentifier("rangeStartButton")

                Image(systemName: settings.direction == .down ? "arrow.down" : "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.textSecondary)

                RangeFieldButton(
                    title: "END",
                    value: Vocabulary.formatted(settings.endNumber),
                    theme: theme
                ) {
                    Haptics.selection()
                    router.rangeField = .end
                }
                .accessibilityIdentifier("rangeEndButton")
            }
            caption(settings.direction == .down
                ? "Counts down from \(Vocabulary.formatted(settings.startNumber)) to \(Vocabulary.formatted(settings.endNumber)) in your voice, then stops."
                : "Counts from \(Vocabulary.formatted(settings.startNumber)) to \(Vocabulary.formatted(settings.endNumber)) in your voice, then stops."
            )
        } else {
            HStack(spacing: 10) {
                RangeFieldButton(
                    title: "START",
                    value: Vocabulary.formatted(settings.startNumber),
                    theme: theme
                ) {
                    Haptics.selection()
                    router.rangeField = .start
                }
                .accessibilityIdentifier("rangeStartButton")

                RangeFieldButton(
                    title: "DURATION",
                    value: TimeFormat.compact(settings.durationSeconds),
                    icon: "timer",
                    theme: theme
                ) {
                    Haptics.selection()
                    router.showDurationEditor = true
                }
                .accessibilityIdentifier("durationButton")
            }
            caption(settings.direction == .down
                ? "Starts at \(Vocabulary.formatted(settings.startNumber)) and counts down for \(TimeFormat.long(settings.durationSeconds)), then stops."
                : "Starts at \(Vocabulary.formatted(settings.startNumber)) and plays for \(TimeFormat.long(settings.durationSeconds)), then stops."
            )
        }
    }

    @ViewBuilder
    private var freeRangeContent: some View {
        HStack(spacing: 10) {
            LockedFieldBox(title: "START", value: "1", theme: theme)
            Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.textSecondary)
            LockedFieldBox(title: "END", value: "Until you stop", theme: theme)
        }
        caption("Free always starts at 1 and keeps counting until you stop.")
        Button {
            Haptics.impact(.light)
            router.showPaywall = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("Unlock custom range & timer")
            }
        }
        .buttonStyle(GlassButtonStyle(theme: theme, height: 46))
        .accessibilityIdentifier("unlockRangeButton")
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Pacing card

    private var pacingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                EyebrowLabel(text: "Pacing", color: theme.textSecondary)
                Spacer()
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.2)) {
                        settings.resetPacing()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("Natural")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(theme.accent.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("resetPacingButton")
                .accessibilityLabel("Reset pacing to natural defaults")
            }

            PacingSliderRow(
                title: "Pause between numbers",
                subtitle: "How long to wait after each number before the next one begins.",
                valueText: String(format: "%.2f s", settings.numberGap),
                value: Binding(
                    get: { settings.numberGap },
                    set: { settings.setNumberGap($0) }
                ),
                range: AppSettings.numberGapRange,
                step: 0.05,
                leadingLabel: "0.5 s · brisk",
                trailingLabel: "2.0 s · relaxed",
                theme: theme
            )
            .accessibilityIdentifier("numberGapSlider")

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            PacingSliderRow(
                title: "Squeeze between words",
                subtitle: "Tightens “nine · hundred · ninety · nine” into one smooth phrase. Tens + ones (“twenty-one”) always flow together.",
                valueText: settings.wordGap < 0.005 ? "Max squeeze" : String(format: "%.2f s", settings.wordGap),
                value: Binding(
                    get: { settings.wordGap },
                    set: { settings.setWordGap($0) }
                ),
                range: AppSettings.wordGapRange,
                step: 0.01,
                leadingLabel: "Tight",
                trailingLabel: "More air",
                theme: theme
            )
            .accessibilityIdentifier("wordGapSlider")

            SqueezeExampleStrip(wordGap: settings.wordGap, theme: theme)
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                if engine.hasStarted {
                    Button {
                        Haptics.impact(.light)
                        engine.togglePause()
                    } label: {
                        Image(systemName: engine.phase == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .frame(width: 60, height: 60)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(PressableCardStyle())
                    .accessibilityIdentifier("pauseResumeButton")
                    .accessibilityLabel(engine.phase == .playing ? "Pause counting" : "Resume counting")
                    .transition(.scale.combined(with: .opacity))
                }

                Button {
                    handlePrimaryTap()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: primaryIcon)
                            .font(.system(size: 18, weight: .bold))
                        Text(primaryTitle)
                            .font(.system(size: 18.5, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 60))
                .accessibilityIdentifier("startStopButton")
                .accessibilityLabel(primaryTitle)

                Button {
                    handleFullscreenTap()
                } label: {
                    Image(systemName: purchases.isPro
                          ? "arrow.up.left.and.arrow.down.right"
                          : "lock.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(purchases.isPro ? theme.textPrimary : theme.textSecondary)
                        .frame(width: 60, height: 60)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("fullscreenButton")
                .accessibilityLabel(purchases.isPro ? "Fullscreen number mode" : "Unlock fullscreen number mode")
            }

            if let error = engine.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(error)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.destructive)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.destructive.opacity(0.12)))
                .accessibilityIdentifier("engineErrorBanner")
            } else if !library.isComplete {
                Text("\(library.recordedCount) of \(library.totalCount) words recorded — tap above to record your voice.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .animation(.snappy(duration: 0.25), value: engine.phase)
    }

    private var primaryTitle: String {
        switch engine.phase {
        case .idle:
            return library.isComplete ? "Start Counting" : "Record Your Voice"
        case .playing, .paused:
            return "Stop Counting"
        case .finished:
            return "Count Again"
        }
    }

    private var primaryIcon: String {
        switch engine.phase {
        case .idle:
            return library.isComplete ? "play.fill" : "mic.fill"
        case .playing, .paused:
            return "stop.fill"
        case .finished:
            return "arrow.counterclockwise"
        }
    }

    private func handlePrimaryTap() {
        switch engine.phase {
        case .idle, .finished:
            guard library.isComplete else {
                // Launched from Count, guided recording walks in counting order
                // (9 → 10, 19 → 20).
                if let next = library.missingWordsInCountingOrder.first {
                    engine.stop()
                    router.recordingTarget = RecorderTarget(wordID: next.id, autoAdvance: true, order: .counting)
                }
                return
            }
            Haptics.impact(.medium)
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
            if !started {
                Haptics.notify(.error)
            }
        case .playing, .paused:
            Haptics.impact(.light)
            engine.stop()
        }
    }

    private func handleFullscreenTap() {
        guard purchases.isPro else {
            Haptics.impact(.light)
            router.showPaywall = true
            return
        }
        guard library.isComplete else {
            if let next = library.missingWordsInCountingOrder.first {
                Haptics.selection()
                engine.stop()
                router.recordingTarget = RecorderTarget(wordID: next.id, autoAdvance: true, order: .counting)
            }
            return
        }
        Haptics.impact(.medium)
        router.showFullscreen = true
    }

    private var footerNote: some View {
        HStack(spacing: 7) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 11, weight: .semibold))
            Text("Keeps counting in the background with your screen off")
                .font(.system(size: 12, weight: .medium, design: .rounded))
        }
        .foregroundStyle(theme.textSecondary)
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Supporting controls

private struct ModeSelector: View {
    @Binding var mode: CountMode
    let theme: AppTheme
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 3) {
            ForEach(CountMode.allCases) { item in
                let selected = mode == item
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.24)) {
                        mode = item
                    }
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? theme.onAccent : theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(theme.accentGradient)
                                    .matchedGeometryEffect(id: "modeSelection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mode_\(item.rawValue)")
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }
}

private struct DirectionSelector: View {
    @Binding var direction: CountDirection
    let theme: AppTheme
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 3) {
            ForEach(CountDirection.allCases) { item in
                let selected = direction == item
                Button {
                    guard !selected else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.24)) {
                        direction = item
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.icon)
                            .font(.system(size: 10, weight: .heavy))
                        Text(item.title)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(selected ? theme.onAccent : theme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background {
                        if selected {
                            Capsule()
                                .fill(theme.accentGradient)
                                .matchedGeometryEffect(id: "directionSelection", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("direction_\(item.rawValue)")
                .accessibilityLabel(item == .down ? "Count down" : "Count up")
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }
}

private struct RangeFieldButton: View {
    let title: String
    let value: String
    var icon: String?
    let theme: AppTheme
    let action: () -> Void

    init(title: String, value: String, icon: String? = nil, theme: AppTheme, action: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.icon = icon
        self.theme = theme
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(theme.textSecondary)
                HStack(spacing: 5) {
                    Text(value)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Spacer(minLength: 0)
                    Image(systemName: icon ?? "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
        .accessibilityAddTraits(.isButton)
    }
}

private struct LockedFieldBox: View {
    let title: String
    let value: String
    let theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(theme.textSecondary)
            HStack(spacing: 5) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.04)))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        }
    }
}

private struct PacingSliderRow: View {
    let title: String
    let subtitle: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let leadingLabel: String
    let trailingLabel: String
    let theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(theme.accent.opacity(0.12)))
            }
            Slider(value: $value, in: range, step: step)
                .tint(theme.accent)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
            HStack {
                Text(leadingLabel)
                Spacer()
                Text(trailingLabel)
            }
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(theme.textSecondary)
            Text(subtitle)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SqueezeExampleStrip: View {
    let wordGap: Double
    let theme: AppTheme
    private let words = ["nine", "hundred", "ninety", "nine"]

    var body: some View {
        HStack(spacing: 8) {
            Text("999")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.textSecondary)
            Spacer(minLength: 4)
            HStack(spacing: CGFloat(wordGap) * 46) {
                ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                    Text(word)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.white.opacity(0.075)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.035)))
        .animation(.easeOut(duration: 0.12), value: wordGap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: 999 spoken as nine, hundred, ninety, nine with \(String(format: "%.2f", wordGap)) seconds between words")
    }
}
