import SwiftUI

struct VoiceView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(VoiceLibrary.self) private var library
    @Environment(SampleVoiceService.self) private var sampleVoice
    @Environment(CountEngine.self) private var engine
    @Environment(AppRouter.self) private var router

    private var theme: AppTheme { themes.theme }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                statusCard
                ForEach(WordGroup.allCases) { group in
                    groupSection(group)
                }
                footnote
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .alert(
            "Sample voice unavailable",
            isPresented: Binding(
                get: { sampleVoice.errorMessage != nil },
                set: { if !$0 { sampleVoice.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sampleVoice.errorMessage ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                EyebrowLabel(text: "Voice library", color: theme.textSecondary)
                Text("Your Voice")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
            }
            Spacer(minLength: 8)
            ZStack {
                ProgressRing(
                    fraction: Double(library.recordedCount) / Double(max(library.totalCount, 1)),
                    lineWidth: 5,
                    tint: theme.accent,
                    track: Color.white.opacity(0.09)
                )
                .frame(width: 50, height: 50)
                VStack(spacing: -1) {
                    Text("\(library.recordedCount)")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.textPrimary)
                    Text("of \(library.totalCount)")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(library.recordedCount) of \(library.totalCount) words recorded")
        }
    }

    // MARK: - Status card

    @ViewBuilder
    private var statusCard: some View {
        if sampleVoice.isGenerating {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.16))
                            .frame(width: 42, height: 42)
                        Image(systemName: "waveform")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Building sample voice…")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(theme.textPrimary)
                        Text("\(sampleVoice.completed) of \(sampleVoice.total) words · using the system voice")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                ProgressTrack(fraction: sampleVoice.progress, theme: theme, height: 7)
                Text("You can replace any word with your own recording later.")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(18)
            .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.05))
            .accessibilityIdentifier("sampleVoiceProgress")
        } else if !library.isComplete {
            incompleteCard
        } else {
            completeCard
        }
    }

    private var incompleteCard: some View {
        let missing = library.missingWords
        let next = missing.first
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(next.map { "Next up: \($0.spoken.capitalized)" } ?? "Almost there")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("nextWordLabel")
                    Text("\(missing.count) \(missing.count == 1 ? "word" : "words") to go · \(TimeFormat.roughEstimate(Double(missing.count) * 5)) to record")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            if let next {
                Button {
                    openRecorder(next, autoAdvance: true)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text("Record next word")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 52))
                .accessibilityIdentifier("recordNextButton")
            }

            Button {
                startSampleVoice()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                    Text("Try sample voice instead")
                }
            }
            .buttonStyle(GlassButtonStyle(theme: theme, height: 46))
            .accessibilityIdentifier("sampleVoiceButton")

            Text("Sample voice uses iOS text-to-speech to fill the missing words. Record over any of them whenever you like.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.05))
    }

    private var completeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("All 30 words recorded")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    Text("Your voice is ready to count to 999,999.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            Button {
                Haptics.selection()
                withAnimation(.snappy(duration: 0.25)) {
                    router.tab = .count
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("Go to Count")
                }
            }
            .buttonStyle(GlassButtonStyle(theme: theme, height: 46))
            .accessibilityIdentifier("goToCountButton")

            Text("Tap any word below to hear it or record a new take.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
        }
        .padding(18)
        .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.05))
        // `.contain` keeps the button's own identifier visible to assistive
        // tech and UI tests while still exposing the card as a container.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voiceCompleteCard")
    }

    // MARK: - Word sections

    private func groupSection(_ group: WordGroup) -> some View {
        let words = Vocabulary.words(in: group)
        let recorded = library.recordedCount(in: group)
        let complete = recorded == words.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(group.title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text(group.caption)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                Spacer(minLength: 6)
                Text("\(recorded)/\(words.count)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(complete ? theme.accent : theme.textSecondary)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(words) { word in
                    WordCard(
                        word: word,
                        recorded: library.contains(word.id),
                        theme: theme
                    ) {
                        openRecorder(word, autoAdvance: false)
                    }
                }
            }
        }
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .bold))
                .padding(.top, 2)
            Text("Every number is stitched from these 30 clips on this iPhone. Nothing is uploaded.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(theme.textSecondary)
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - Actions

    private func openRecorder(_ word: CountingWord, autoAdvance: Bool) {
        if engine.phase != .idle {
            engine.stop()
        }
        Haptics.selection()
        // The Voice tab always keeps its grouped order for guided recording.
        router.recordingTarget = RecorderTarget(wordID: word.id, autoAdvance: autoAdvance, order: .grouped)
    }

    private func startSampleVoice() {
        if engine.phase != .idle {
            engine.stop()
        }
        Haptics.impact(.light)
        Task {
            await sampleVoice.fillMissing(into: library)
        }
    }
}

private struct WordCard: View {
    let word: CountingWord
    let recorded: Bool
    let theme: AppTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(word.display)
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(word.spoken)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 2)
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Circle()
                            .fill(recorded ? theme.accent.opacity(0.18) : Color.white.opacity(0.06))
                            .frame(width: 36, height: 36)
                        Image(systemName: recorded ? "waveform" : "mic.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(recorded ? theme.accent : theme.textSecondary.opacity(0.75))
                    }
                    if recorded {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.accent, theme.top)
                            .offset(x: 3, y: 3)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(recorded ? theme.accent.opacity(0.10) : Color.white.opacity(0.05))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(recorded ? theme.accent.opacity(0.36) : Color.white.opacity(0.09), lineWidth: 1)
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityIdentifier("wordCard_\(word.id)")
        .accessibilityLabel(recorded ? "\(word.spoken), recorded" : "\(word.spoken), not recorded")
        .accessibilityHint("Opens the recorder for this word")
    }
}
