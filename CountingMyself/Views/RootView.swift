import SwiftUI

struct RootView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(AppSettings.self) private var settings
    @Environment(VoiceLibrary.self) private var library
    @Environment(PurchaseManager.self) private var purchases
    @Environment(CountEngine.self) private var engine
    @Environment(SampleVoiceService.self) private var sampleVoice
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        let theme = themes.theme

        ZStack {
            ThemeBackground(theme: theme)

            VStack(spacing: 0) {
                Group {
                    switch router.tab {
                    case .count:
                        CountView()
                    case .voice:
                        VoiceView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !purchases.isPro {
                    BannerAdView()
                        .padding(.horizontal, 14)
                        .padding(.top, 2)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                CustomTabBar(selection: $router.tab)
            }
        }
        .preferredColorScheme(.dark)
        .tint(theme.accent)
        .animation(.snappy(duration: 0.3), value: purchases.isPro)
        .sheet(isPresented: $router.showPaywall) {
            PaywallView()
        }
        .sheet(item: $router.recordingTarget) { target in
            RecorderSheet(initialWordID: target.wordID, autoAdvance: target.autoAdvance, order: target.order)
        }
        .sheet(item: $router.rangeField) { field in
            NumberEntrySheet(field: field)
        }
        .sheet(isPresented: $router.showDurationEditor) {
            DurationSheet()
        }
        .fullScreenCover(isPresented: $router.showFullscreen) {
            FullscreenCountView()
        }
        .task {
            await runLaunchTasks()
        }
        .onChange(of: settings.numberGap) { _, newValue in
            engine.updateGaps(numberGap: newValue, wordGap: settings.wordGap)
        }
        .onChange(of: settings.wordGap) { _, newValue in
            engine.updateGaps(numberGap: settings.numberGap, wordGap: newValue)
        }
    }

    @MainActor
    private func runLaunchTasks() async {
        #if DEBUG
        if DebugBootstrap.shouldLoadSample, !library.isComplete {
            await sampleVoice.fillMissing(into: library)
        }
        if router.debugAutoStart, library.isComplete {
            try? await Task.sleep(nanoseconds: 500_000_000)
            _ = engine.start(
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
        }
        if DebugBootstrap.wantsFullscreen, purchases.isPro, library.isComplete {
            if !router.debugAutoStart {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            router.showFullscreen = true
        }
        await DebugBootstrap.presentLaunchSheetIfNeeded(router: router, library: library)
        #endif
    }
}

// MARK: - Tab bar

struct CustomTabBar: View {
    @Environment(ThemeManager.self) private var themes
    @Binding var selection: AppTab
    @Namespace private var selectionNamespace

    var body: some View {
        let theme = themes.theme
        HStack(spacing: 6) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    guard selection != tab else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.28)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(selected ? theme.accent : theme.textSecondary.opacity(0.82))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(theme.accent.opacity(0.14))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(theme.accent.opacity(0.32), lineWidth: 1)
                                }
                                .matchedGeometryEffect(id: "tabSelection", in: selectionNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab_\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background {
            Rectangle()
                .fill(theme.bottom.opacity(0.92))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: - Free-plan banner ad

private struct AdCreative: Identifiable, Equatable {
    let id: Int
    let icon: String
    let colors: [Color]
    let title: String
    let subtitle: String
    let cta: String
}

/// Banner shown to free users above the tab bar.
///
/// This is a self-contained house ad unit so the app has no third-party SDK
/// dependency. To serve real ads, swap the body of this view for your ad
/// network's banner view (for example Google Mobile Ads' `BannerView`), keeping
/// the same height and the `isPro` gating in `RootView`.
struct BannerAdView: View {
    @Environment(ThemeManager.self) private var themes
    @State private var index = 0

    private let creatives: [AdCreative] = [
        AdCreative(
            id: 0,
            icon: "moon.stars.fill",
            colors: [Color(hex: 0x5661D8), Color(hex: 0x2B2F7A)],
            title: "Wind Down",
            subtitle: "Calm sleep stories, read softly",
            cta: "Get"
        ),
        AdCreative(
            id: 1,
            icon: "checkmark.circle.fill",
            colors: [Color(hex: 0x3A9BC9), Color(hex: 0x1C4E78)],
            title: "Tally — Habit Tracker",
            subtitle: "Build a streak, one day at a time",
            cta: "Install"
        ),
        AdCreative(
            id: 2,
            icon: "sparkles",
            colors: [Color(hex: 0x8C6AE0), Color(hex: 0x4A2F99)],
            title: "Numera",
            subtitle: "Playful ways to learn big numbers",
            cta: "Open"
        )
    ]

    var body: some View {
        let theme = themes.theme
        let creative = creatives[index % creatives.count]

        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: creative.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: creative.icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("AD")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.12)))
                    Text(creative.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text(creative.subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 4)

            Text(creative.cta)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(theme.onAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(theme.accentGradient))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.065))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Advertisement: \(creative.title). \(creative.subtitle)")
        .accessibilityIdentifier("bannerAd")
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 6_500_000_000)
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.3)) {
                    index = (index + 1) % creatives.count
                }
            }
        }
    }
}
