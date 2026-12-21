import SwiftUI

struct SettingsView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(PurchaseManager.self) private var purchases
    @Environment(VoiceLibrary.self) private var library
    @Environment(CountEngine.self) private var engine
    @Environment(SampleVoiceService.self) private var sampleVoice
    @Environment(AppRouter.self) private var router

    @State private var showEraseDialog = false

    private var theme: AppTheme { themes.theme }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                proCard
                themesSection
                playbackCard
                recordingsCard
                aboutCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .confirmationDialog(
            "Erase all recordings?",
            isPresented: $showEraseDialog,
            titleVisibility: .visible
        ) {
            Button("Erase \(library.recordedCount) recordings", role: .destructive) {
                eraseAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every word from your voice library on this iPhone. It can't be undone.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                EyebrowLabel(text: "Preferences", color: theme.textSecondary)
                Text("Make it yours")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.07))
                    .frame(width: 44, height: 44)
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: - Pro

    @ViewBuilder
    private var proCard: some View {
        if purchases.isPro {
            HStack(spacing: 13) {
                ZStack {
                    Circle()
                        .fill(theme.accent.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pro is unlocked")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    Text("Custom ranges, countdown, fullscreen mode and an ad-free night screen are active.")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.07))
            .accessibilityIdentifier("proUnlockedCard")
        } else {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top, spacing: 13) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.18))
                            .frame(width: 44, height: 44)
                        Image(systemName: "sparkles")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Counting Myself Pro")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(theme.textPrimary)
                        Text("Choose a range, count down, go fullscreen, set a timer, and remove banner ads.")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                Button {
                    Haptics.impact(.light)
                    router.showPaywall = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("See Pro — \(purchases.displayPrice)")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 48))
                .accessibilityIdentifier("settingsUnlockButton")
            }
            .padding(18)
            .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.05))
        }
    }

    // MARK: - Themes

    private var themesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            EyebrowLabel(text: "Night themes", color: theme.textSecondary)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                ForEach(AppTheme.all) { option in
                    ThemeSwatchCard(option: option, selected: themes.themeID == option.id) {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: 0.3)) {
                            themes.select(option.id)
                        }
                    }
                }
            }

            Text("Light blue and pastel purple accents on deep night backgrounds, with white and soft grey text.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Playback info

    private var playbackCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            EyebrowLabel(text: "Playback & privacy", color: theme.textSecondary)

            InfoRow(
                icon: "moon.stars.fill",
                title: "Background playback",
                detail: "Keeps counting with the screen off or while you use other apps.",
                theme: theme
            )
            divider
            InfoRow(
                icon: "waveform.path",
                title: "Natural stitching",
                detail: "Trims silence from each clip and blends words with a short crossfade.",
                theme: theme
            )
            divider
            InfoRow(
                icon: "lock.shield.fill",
                title: "Stays on this iPhone",
                detail: "Your recordings are saved locally. Nothing is uploaded.",
                theme: theme
            )
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 1)
    }

    // MARK: - Recordings

    private var recordingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            EyebrowLabel(text: "Voice library", color: theme.textSecondary)

            Text("\(library.recordedCount) of \(library.totalCount) words recorded")
                .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
            Text(sampleVoice.isGenerating
                 ? "Sample voice is being generated…"
                 : "30 short clips power every number up to 999,999.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)

            Button {
                showEraseDialog = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("Erase all recordings")
                }
            }
            .buttonStyle(GlassButtonStyle(theme: theme, height: 46, tint: theme.destructive))
            .disabled(library.recordedCount == 0 || sampleVoice.isGenerating)
            .opacity(library.recordedCount == 0 || sampleVoice.isGenerating ? 0.45 : 1)
            .accessibilityIdentifier("eraseRecordingsButton")
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
    }

    // MARK: - About

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            EyebrowLabel(text: "About", color: theme.textSecondary)
            Text("Counting Myself")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
            Text("Record 30 words once and the app stitches them into every number from 1 to 999,999 — with a pace and squeeze that feel like you.")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Version \(versionString) (\(buildString))")
                Spacer()
                Text("Made for slow nights")
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(theme.textSecondary.opacity(0.85))
            .padding(.top, 2)
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
    }

    private var versionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }

    private var buildString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    // MARK: - Actions

    private func eraseAll() {
        guard !sampleVoice.isGenerating else { return }
        if engine.phase != .idle {
            engine.stop()
        }
        library.removeAll()
        Haptics.notify(.warning)
    }
}

private struct ThemeSwatchCard: View {
    let option: AppTheme
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [option.top, option.bottom], startPoint: .top, endPoint: .bottom)

                    Circle()
                        .fill(option.accent.opacity(0.40))
                        .frame(width: 86, height: 86)
                        .blur(radius: 18)
                        .offset(x: 86, y: -28)
                    Circle()
                        .fill(option.accentSecondary.opacity(0.36))
                        .frame(width: 76, height: 76)
                        .blur(radius: 16)
                        .offset(x: -16, y: 46)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("123")
                            .font(.system(size: 27, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(option.textPrimary)
                        Text(option.name)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(option.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(option.tagline)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(option.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .padding(13)
                }
                .frame(height: 122)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            selected ? option.accent : Color.white.opacity(0.12),
                            lineWidth: selected ? 2.5 : 1
                        )
                }

                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(option.accent, option.top)
                        .padding(8)
                }
            }
            .shadow(color: selected ? option.accent.opacity(0.3) : .clear, radius: 14, x: 0, y: 6)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityIdentifier("themeCard_\(option.id)")
        .accessibilityLabel("\(option.name), \(option.tagline)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

private struct InfoRow: View {
    let icon: String
    let title: String
    let detail: String
    let theme: AppTheme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.13))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text(detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
