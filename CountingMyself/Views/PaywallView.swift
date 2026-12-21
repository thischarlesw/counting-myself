import SwiftUI

struct PaywallView: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dismiss) private var dismiss

    @State private var errorMessage: String?
    @State private var didAppear = false

    private var theme: AppTheme { themes.theme }

    private let features: [(icon: String, title: String, detail: String)] = [
        ("scope", "Start and end anywhere", "Count up or down between any two numbers from 1 to 999,999."),
        ("timer", "Play for a set duration", "From a 5-minute wind-down to an 8-hour stretch."),
        ("arrow.up.left.and.arrow.down.right", "Fullscreen number mode", "Just the number, big and calm — in portrait or landscape."),
        ("rectangle.slash", "No banner ads", "A calmer night screen, with nothing else on it."),
        ("infinity", "One-time unlock", "Pay once. No subscription. Yours forever.")
    ]

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)

            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.textPrimary)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(PressableCardStyle())
                        .accessibilityIdentifier("paywallCloseButton")
                        .accessibilityLabel("Close")
                    }

                    heroBadge
                        .scaleEffect(didAppear ? 1 : 0.85)
                        .opacity(didAppear ? 1 : 0)

                    VStack(spacing: 7) {
                        Text(purchases.isPro ? "Pro is unlocked" : "Counting Myself Pro")
                            .font(.system(size: 31, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                        Text(purchases.isPro
                             ? "Custom ranges, timers and an ad-free night screen are all active."
                             : "Count in your voice, your way.")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    if purchases.isPro {
                        unlockedArea
                    } else {
                        featureCard
                        purchaseArea
                    }

                    Text("Your recordings and settings stay on this iPhone. Pro unlocks counting options inside the app.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.hidden)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.05)) {
                didAppear = true
            }
            if !purchases.isPro {
                Task { await purchases.loadProduct() }
            }
        }
    }

    // MARK: - Hero

    private var heroBadge: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [theme.accent.opacity(0.35), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 72
                    )
                )
                .frame(width: 144, height: 144)

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.7), theme.accentSecondary.opacity(0.35)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
                .frame(width: 96, height: 96)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 76, height: 76)

            Image(systemName: purchases.isPro ? "checkmark.seal.fill" : "lock.open.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.accent, theme.accentSecondary],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .symbolRenderingMode(.hierarchical)
        }
        .frame(height: 116)
        .accessibilityHidden(true)
    }

    // MARK: - Features

    private var featureCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(features.enumerated()), id: \.offset) { index, feature in
                HStack(alignment: .top, spacing: 13) {
                    ZStack {
                        Circle()
                            .fill(theme.accent.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Image(systemName: feature.icon)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.title)
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(theme.textPrimary)
                        Text(feature.detail)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)

                if index < features.count - 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.07))
                        .frame(height: 1)
                        .padding(.leading, 51)
                }
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 8)
        .cardStyle(cornerRadius: 24)
    }

    // MARK: - Purchase

    private var purchaseArea: some View {
        VStack(spacing: 12) {
            Button {
                Task { await buy() }
            } label: {
                HStack(spacing: 9) {
                    if purchases.isPurchasing {
                        ProgressView()
                            .tint(theme.onAccent)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(purchases.isPurchasing ? "Unlocking…" : "Unlock for \(purchases.displayPrice)")
                }
            }
            .buttonStyle(PrimaryButtonStyle(theme: theme, height: 60, isEnabled: !purchases.isPurchasing))
            .disabled(purchases.isPurchasing)
            .accessibilityIdentifier("purchaseButton")

            Button {
                Task { await restore() }
            } label: {
                HStack(spacing: 7) {
                    if purchases.isRestoring {
                        ProgressView()
                            .tint(theme.textPrimary)
                            .scaleEffect(0.8)
                    }
                    Text(purchases.isRestoring ? "Restoring…" : "Restore Purchases")
                }
            }
            .buttonStyle(GlassButtonStyle(theme: theme, height: 48))
            .disabled(purchases.isRestoring)
            .accessibilityIdentifier("restoreButton")

            if let message = errorMessage ?? purchases.lastError {
                Text(message)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.destructive)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("paywallMessage")
            }

            Text("One-time purchase · charged to your Apple Account · no subscription")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var unlockedArea: some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                ForEach(Array(features.enumerated()), id: \.offset) { _, feature in
                    HStack(spacing: 11) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(theme.accent)
                        Text(feature.title)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.textPrimary)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(18)
            .cardStyle(cornerRadius: 24, tint: theme.accent.opacity(0.06))

            Button {
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .heavy))
                    Text("Done")
                }
            }
            .buttonStyle(PrimaryButtonStyle(theme: theme, height: 58))
            .accessibilityIdentifier("paywallDoneButton")
        }
    }

    // MARK: - Actions

    private func buy() async {
        errorMessage = nil
        Haptics.impact(.light)
        let outcome = await purchases.purchase()
        switch outcome {
        case .unlocked:
            Haptics.notify(.success)
            dismiss()
        case .cancelled:
            break
        case .pending:
            errorMessage = "Purchase is pending approval. You'll be unlocked as soon as it's approved."
        case .failed(let message):
            errorMessage = message
            Haptics.notify(.error)
        }
    }

    private func restore() async {
        errorMessage = nil
        Haptics.impact(.light)
        let restored = await purchases.restore()
        if restored {
            Haptics.notify(.success)
        } else {
            Haptics.notify(.warning)
        }
    }
}
