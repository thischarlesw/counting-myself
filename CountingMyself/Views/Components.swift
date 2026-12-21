import SwiftUI

// MARK: - Background

struct ThemeBackground: View {
    let theme: AppTheme

    var body: some View {
        ZStack {
            theme.gradient
            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.accent.opacity(0.32), theme.accent.opacity(0)],
                            center: .center,
                            startRadius: 0,
                            endRadius: width * 0.62
                        )
                    )
                    .frame(width: width * 1.35, height: width * 1.35)
                    .position(x: width * 0.88, y: height * 0.06)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.accentSecondary.opacity(0.28), theme.accentSecondary.opacity(0)],
                            center: .center,
                            startRadius: 0,
                            endRadius: width * 0.6
                        )
                    )
                    .frame(width: width * 1.3, height: width * 1.3)
                    .position(x: width * 0.06, y: height * 0.64)

                StarField(accent: theme.accent)
            }
        }
        .ignoresSafeArea()
    }
}

private struct StarField: View {
    let accent: Color

    var body: some View {
        Canvas { context, size in
            for index in 0..<46 {
                let x = pseudoRandom(index * 7 + 3) * size.width
                let y = pseudoRandom(index * 13 + 5) * size.height * 0.7
                let radius = 0.5 + pseudoRandom(index * 17 + 9) * 1.05
                let opacity = 0.05 + pseudoRandom(index * 23 + 1) * 0.24
                let color: Color = index % 5 == 0 ? accent.opacity(opacity + 0.05) : Color.white.opacity(opacity)
                let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }

    private func pseudoRandom(_ seed: Int) -> CGFloat {
        let value = sin(Double(seed) * 12.9898 + 78.233) * 43_758.5453
        return CGFloat(value - floor(value))
    }
}

// MARK: - Cards & buttons

private struct CardBackground: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.105), Color.white.opacity(0.045)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(tint)
                        }
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
    }
}

extension View {
    func cardStyle(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        modifier(CardBackground(cornerRadius: cornerRadius, tint: tint))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    let theme: AppTheme
    var height: CGFloat = 60
    var cornerRadius: CGFloat?
    var isEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius ?? height / 2, style: .continuous)
        configuration.label
            .foregroundStyle(isEnabled ? theme.onAccent : theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                shape
                    .fill(isEnabled ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.08)))
                    .overlay {
                        shape.strokeBorder(Color.white.opacity(isEnabled ? 0.30 : 0.08), lineWidth: 1)
                    }
                    .shadow(
                        color: isEnabled ? theme.accent.opacity(configuration.isPressed ? 0.12 : 0.34) : .clear,
                        radius: 18,
                        x: 0,
                        y: 8
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct GlassButtonStyle: ButtonStyle {
    let theme: AppTheme
    var height: CGFloat = 52
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(tint ?? theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(shape.fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.075)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Small pieces

struct EyebrowLabel: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .tracking(1.5)
            .foregroundStyle(color)
    }
}

struct GlassPill: View {
    let text: String
    var icon: String?
    let theme: AppTheme
    var tint: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .tracking(0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(tint?.opacity(0.16) ?? Color.white.opacity(0.08)))
        .foregroundStyle(tint ?? theme.textSecondary)
        .overlay(Capsule().strokeBorder(tint?.opacity(0.36) ?? Color.white.opacity(0.12), lineWidth: 1))
    }
}

struct StatColumn: View {
    let label: String
    let value: String
    let theme: AppTheme
    var accent: Bool = false

    var body: some View {
        VStack(spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(theme.textSecondary)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent ? theme.accent : theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Progress & tracks

struct ProgressTrack: View {
    let fraction: Double
    let theme: AppTheme
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(theme.accentGradient)
                    .frame(width: proxy.size.width * clamped)
                    .opacity(clamped > 0.0005 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(.linear(duration: 0.25), value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(min(max(fraction, 0), 1) * 100)) percent")
    }
}

struct IndeterminateTrack: View {
    let theme: AppTheme
    let active: Bool
    var height: CGFloat = 8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { timeline in
            GeometryReader { proxy in
                let width = proxy.size.width
                let period: TimeInterval = 2.4
                let phase = active
                    ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    if active {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        theme.accent.opacity(0),
                                        theme.accent,
                                        theme.accentSecondary,
                                        theme.accentSecondary.opacity(0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: width * 0.42)
                            .offset(x: -width * 0.42 + (width * 1.42) * CGFloat(phase))
                            .opacity(0.95)
                    } else {
                        Capsule()
                            .fill(theme.accent.opacity(0.28))
                            .frame(width: width * 0.12)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Waveforms

struct EqualizerBars: View {
    let active: Bool
    let tint: Color
    var idleTint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<4, id: \.self) { index in
                    let wave = (sin(time * (5.2 + Double(index) * 1.35) + Double(index) * 1.9) + 1) / 2
                    let barHeight: CGFloat = active ? 5 + CGFloat(wave) * 11 : 4
                    Capsule()
                        .fill(active ? tint : idleTint.opacity(0.65))
                        .frame(width: 3, height: barHeight)
                }
            }
            .frame(width: 22, height: 16)
        }
        .accessibilityHidden(true)
    }
}

/// Equal-width bars for the live/review waveform in the recorder.
struct WaveformBars: View {
    let levels: [Double]
    let tint: Color
    let idleTint: Color
    var usePlaceholder: Bool = false
    var barCount: Int = 36
    var maxHeight: CGFloat = 70

    var body: some View {
        let display = displayLevels()
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(display.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(usePlaceholder ? idleTint : tint.opacity(0.45 + 0.55 * min(1, level)))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, maxHeight * CGFloat(0.06 + 0.94 * min(1, level))))
            }
        }
        .frame(height: maxHeight)
        .animation(.easeOut(duration: 0.09), value: display)
    }

    private func displayLevels() -> [Double] {
        if usePlaceholder {
            return (0..<barCount).map { index in
                let primary = abs(sin(Double(index) * 0.52))
                let secondary = 0.55 + 0.45 * abs(sin(Double(index) * 0.17 + 1.2))
                return 0.14 + 0.42 * primary * secondary
            }
        }
        if levels.isEmpty {
            return Array(repeating: 0.05, count: barCount)
        }
        let slice = Array(levels.suffix(barCount))
        return Array(repeating: 0.05, count: max(0, barCount - slice.count)) + slice
    }
}

// MARK: - Recording progress ring

struct ProgressRing: View {
    let fraction: Double
    let lineWidth: CGFloat
    let tint: Color
    let track: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.65), tint, tint.opacity(0.9)],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: fraction)
        }
        .accessibilityHidden(true)
    }
}
