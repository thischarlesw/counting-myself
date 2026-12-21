import SwiftUI

// MARK: - Number entry (start / end)

/// Custom numeric keypad sheet for choosing a start or end number. Avoids the
/// system keyboard so the night palette and large numerals stay consistent.
struct NumberEntrySheet: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(AppSettings.self) private var settings
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dismiss) private var dismiss

    let field: RangeField

    @State private var digits: String = ""
    @State private var errorFlash = false

    private var theme: AppTheme { themes.theme }

    private var title: String {
        field == .start ? "Start number" : "End number"
    }

    private var subtitle: String {
        switch field {
        case .start:
            return settings.direction == .down
                ? "Counting down begins at this number. Choose anything from 1 to 999,999."
                : "Counting begins at this number. Choose anything from 1 to 999,999."
        case .end:
            return settings.direction == .down
                ? "The countdown stops after this number. Choose anything from 1 to 999,999."
                : "The count stops after this number. Choose anything from 1 to 999,999."
        }
    }

    private var enteredValue: Int? {
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        return value
    }

    private var validationMessage: String? {
        guard let value = enteredValue else { return nil }
        if value < Vocabulary.minNumber { return "The lowest number is 1." }
        if value > Vocabulary.maxNumber { return "The highest number is 999,999." }
        return nil
    }

    private var isValid: Bool {
        guard let value = enteredValue else { return false }
        return value >= Vocabulary.minNumber && value <= Vocabulary.maxNumber
    }

    private var companionNote: String? {
        guard let value = enteredValue, isValid else { return nil }
        switch (field, settings.direction) {
        case (.start, .up):
            if value > settings.endNumber {
                return "Your end number will be raised to \(Vocabulary.formatted(value))."
            }
            return nil
        case (.start, .down):
            if value < settings.endNumber {
                return "Your end number will be lowered to \(Vocabulary.formatted(value))."
            }
            return nil
        case (.end, .up):
            if value < settings.startNumber {
                return "Your start number will be lowered to \(Vocabulary.formatted(value))."
            }
            return nil
        case (.end, .down):
            if value > settings.startNumber {
                return "Your start number will be raised to \(Vocabulary.formatted(value))."
            }
            return nil
        }
    }

    private var displayedNumber: String {
        if digits.isEmpty { return "0" }
        if let value = Int(digits) { return Vocabulary.formatted(value) }
        return digits
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)

            VStack(spacing: 0) {
                HStack {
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
                    .accessibilityIdentifier("numberEntryCloseButton")
                    .accessibilityLabel("Close")

                    Spacer()

                    Text(title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)

                    Spacer()

                    Color.clear.frame(width: 38, height: 38)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)

                Spacer(minLength: 10)

                Text(subtitle)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)

                Text(displayedNumber)
                    .font(.system(size: 76, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        digits.isEmpty
                            ? theme.textSecondary.opacity(0.5)
                            : (validationMessage != nil ? theme.destructive : theme.textPrimary)
                    )
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.18), value: digits)
                    .accessibilityIdentifier("numberEntryDisplay")
                    .accessibilityLabel("\(title): \(displayedNumber)")

                Text("1 – 999,999")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(theme.textSecondary.opacity(0.85))
                    .padding(.top, 2)

                Group {
                    if let validationMessage {
                        Text(validationMessage)
                            .foregroundStyle(theme.destructive)
                    } else if let companionNote {
                        Text(companionNote)
                            .foregroundStyle(theme.accent)
                    } else {
                        Text(" ")
                    }
                }
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .frame(minHeight: 34)
                .padding(.horizontal, 28)
                .padding(.top, 6)
                .accessibilityIdentifier("numberEntryHint")

                Spacer(minLength: 4)

                NumberKeypad(
                    onDigit: { append($0) },
                    onDelete: { deleteLast() },
                    onClear: { digits = "" }
                )
                .padding(.horizontal, 26)

                Button {
                    save()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .heavy))
                        Text(field == .start ? "Set start number" : "Set end number")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 56, isEnabled: isValid))
                .disabled(!isValid)
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 22)
                .accessibilityIdentifier("numberEntrySaveButton")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            let initial = field == .start ? settings.startNumber : settings.endNumber
            digits = String(initial)
        }
    }

    private func append(_ digit: String) {
        Haptics.selection()
        // Drop leading zeros; cap at six digits.
        var candidate = digits
        if candidate == "0" { candidate = "" }
        guard candidate.count < 6 else { return }
        candidate.append(digit)
        if candidate == "0" { candidate = "0" }
        digits = candidate
    }

    private func deleteLast() {
        Haptics.selection()
        if !digits.isEmpty {
            digits.removeLast()
        }
    }

    private func save() {
        guard let value = enteredValue, isValid else {
            errorFlash.toggle()
            return
        }
        switch field {
        case .start:
            settings.setStart(value)
        case .end:
            settings.setEnd(value)
        }
        Haptics.notify(.success)
        dismiss()
    }
}

private struct NumberKeypad: View {
    @Environment(ThemeManager.self) private var themes
    let onDigit: (String) -> Void
    let onDelete: () -> Void
    let onClear: () -> Void

    private let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"]
    ]

    var body: some View {
        let theme = themes.theme
        VStack(spacing: 9) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 9) {
                    ForEach(row, id: \.self) { digit in
                        keyButton(title: digit, theme: theme) {
                            onDigit(digit)
                        }
                        .accessibilityIdentifier("keypad_\(digit)")
                    }
                }
            }
            HStack(spacing: 9) {
                keyButton(title: "C", theme: theme, isSecondary: true) {
                    onClear()
                }
                .accessibilityIdentifier("keypad_clear")
                .accessibilityLabel("Clear")

                keyButton(title: "0", theme: theme) {
                    onDigit("0")
                }
                .accessibilityIdentifier("keypad_0")

                Button {
                    onDelete()
                } label: {
                    Image(systemName: "delete.left.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.055)))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("keypad_delete")
                .accessibilityLabel("Delete last digit")
            }
        }
    }

    private func keyButton(
        title: String,
        theme: AppTheme,
        isSecondary: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(isSecondary ? theme.textSecondary : theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(isSecondary ? 0.045 : 0.075)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(PressableCardStyle())
    }
}

// MARK: - Duration

struct DurationSheet: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var hours = 0
    @State private var minutes = 30
    @State private var seconds = 0

    private var theme: AppTheme { themes.theme }

    private let hourRange = Array(0...23)
    private let minuteRange = Array(0...59)
    private let secondRange = Array(0...59)

    private let presets: [(title: String, seconds: Double)] = [
        ("5 min", 300),
        ("15 min", 900),
        ("30 min", 1_800),
        ("1 hr", 3_600),
        ("2 hr", 7_200),
        ("8 hr", 28_800)
    ]

    private var totalSeconds: Double {
        Double(hours * 3600 + minutes * 60 + seconds)
    }

    private var isValid: Bool {
        totalSeconds >= AppSettings.minDuration
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)

            VStack(spacing: 0) {
                HStack {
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
                    .accessibilityIdentifier("durationCloseButton")
                    .accessibilityLabel("Close")

                    Spacer()

                    Text("Play duration")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)

                    Spacer()

                    Color.clear.frame(width: 38, height: 38)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)

                Text("When the timer runs out, counting stops after the number it's speaking.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 16)

                Text(TimeFormat.long(totalSeconds))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(isValid ? theme.textPrimary : theme.textSecondary.opacity(0.6))
                    .monospacedDigit()
                    .padding(.top, 14)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: totalSeconds)
                    .accessibilityIdentifier("durationSummaryLabel")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.title) { preset in
                            let selected = Int(totalSeconds) == Int(preset.seconds)
                            Button {
                                Haptics.selection()
                                apply(seconds: preset.seconds)
                            } label: {
                                Text(preset.title)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(selected ? theme.onAccent : theme.textPrimary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background {
                                        Capsule().fill(selected ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.07)))
                                    }
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0.25 : 0.12), lineWidth: 1))
                            }
                            .buttonStyle(PressableCardStyle())
                            .accessibilityIdentifier("durationPreset_\(preset.title.replacingOccurrences(of: " ", with: ""))")
                        }
                    }
                    .padding(.horizontal, 22)
                }
                .padding(.top, 16)

                Spacer(minLength: 8)

                HStack(spacing: 0) {
                    wheelColumn(title: "HOURS", range: hourRange, selection: $hours, suffix: "hr")
                    wheelColumn(title: "MINUTES", range: minuteRange, selection: $minutes, suffix: "min")
                    wheelColumn(title: "SECONDS", range: secondRange, selection: $seconds, suffix: "sec")
                }
                .frame(height: 232)
                .padding(.horizontal, 14)
                .background {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                }
                .padding(.horizontal, 20)
                .accessibilityIdentifier("durationPickers")

                Text(isValid ? "Counting stops after \(TimeFormat.long(totalSeconds))." : "Choose at least 10 seconds.")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(isValid ? theme.textSecondary : theme.destructive)
                    .padding(.top, 14)

                Spacer(minLength: 8)

                Button {
                    settings.setDuration(totalSeconds)
                    Haptics.notify(.success)
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .font(.system(size: 14, weight: .bold))
                        Text("Set duration")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 56, isEnabled: isValid))
                .disabled(!isValid)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 22)
                .accessibilityIdentifier("durationSaveButton")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            let total = Int(settings.durationSeconds)
            hours = min(total / 3600, 23)
            minutes = (total % 3600) / 60
            seconds = total % 60
        }
    }

    private func wheelColumn(
        title: String,
        range: [Int],
        selection: Binding<Int>,
        suffix: String
    ) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(theme.textSecondary)
                .padding(.top, 12)
            Picker(title, selection: selection) {
                ForEach(range, id: \.self) { value in
                    Text("\(value) \(suffix)")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.textPrimary)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityIdentifier("durationPicker_\(title.lowercased())")
    }

    private func apply(seconds presetSeconds: Double) {
        let total = Int(presetSeconds)
        hours = total / 3600
        minutes = (total % 3600) / 60
        seconds = total % 60
    }
}
