import AVFoundation
import SwiftUI
import UIKit

/// Guided recorder for a single vocabulary word. Records up to 3 seconds,
/// lets the user preview and retake, then saves the take into `VoiceLibrary`.
struct RecorderSheet: View {
    @Environment(ThemeManager.self) private var themes
    @Environment(VoiceLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss

    let autoAdvance: Bool
    let order: RecorderOrder

    private enum Stage: Equatable {
        case idle
        case recording
        case review
    }

    @State private var wordID: String
    @State private var stage: Stage = .idle
    @State private var recorder = VoiceRecorder()
    @State private var player = ClipPlayer()
    @State private var pendingURL: URL?
    @State private var capturedLevels: [Double] = []
    @State private var message: String?
    @State private var showPermissionAlert = false
    @State private var showDeleteDialog = false
    @State private var isPreparing = false

    init(initialWordID: String, autoAdvance: Bool, order: RecorderOrder = .grouped) {
        self.autoAdvance = autoAdvance
        self.order = order
        let fallback = order.words.first?.id ?? "digit_0"
        let resolved = Vocabulary.wordsByID[initialWordID] != nil ? initialWordID : fallback
        _wordID = State(initialValue: resolved)
    }

    private var theme: AppTheme { themes.theme }

    private var word: CountingWord {
        Vocabulary.wordsByID[wordID] ?? Vocabulary.all[0]
    }

    private var existingURL: URL? {
        library.url(forKey: wordID)
    }

    private var isPreviewingPending: Bool {
        guard let pendingURL else { return false }
        return player.isPlaying && player.playingURL == pendingURL
    }

    private var isPreviewingExisting: Bool {
        guard let existingURL else { return false }
        return player.isPlaying && player.playingURL == existingURL
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)

            VStack(spacing: 0) {
                topBar
                wordHeader
                waveformPanel
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                Spacer(minLength: 8)
                statusArea
                controlArea
                    .padding(.top, 12)
                    .padding(.bottom, 26)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            recorder.onFinish = { url, duration in
                handleRecordingFinished(url: url, duration: duration)
            }
        }
        .onDisappear {
            cleanupOnDisappear()
        }
        .alert("Microphone access needed", isPresented: $showPermissionAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Allow microphone access for Counting Myself in Settings so it can hear your voice.")
        }
        .confirmationDialog(
            "Delete “\(word.spoken)”?",
            isPresented: $showDeleteDialog,
            titleVisibility: .visible
        ) {
            Button("Delete recording", role: .destructive) {
                deleteExisting()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can always record it again.")
        }
    }

    // MARK: - Header

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                closeSheet()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityIdentifier("closeRecorderButton")
            .accessibilityLabel("Close recorder")

            Spacer()

            VStack(spacing: 2) {
                Text(autoAdvance ? "Guided recording" : "Record word")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text("\(library.recordedCount) of \(library.totalCount) recorded")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.textSecondary)
                    .accessibilityIdentifier("recorderProgressLabel")
            }

            Spacer()

            Color.clear
                .frame(width: 38, height: 38)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private var wordHeader: some View {
        VStack(spacing: 7) {
            Text("\(word.group.title.uppercased()) · \(word.display)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(theme.accent)
            Text(word.spoken.capitalized)
                .font(.system(size: 46, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .contentTransition(.opacity)
                .accessibilityIdentifier("recorderWordLabel")
            Text(promptText)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 34)
        }
        .padding(.top, 4)
    }

    private var promptText: String {
        switch stage {
        case .idle:
            return word.group == .scales
                ? "Say “\(word.spoken)” clearly and naturally."
                : "Say “\(word.spoken)” like you're counting out loud."
        case .recording:
            return "Listening…"
        case .review:
            return "How does that sound?"
        }
    }

    // MARK: - Waveform

    private var waveformPanel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.white.opacity(0.045))
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    stage == .recording ? theme.accent.opacity(0.5) : Color.white.opacity(0.09),
                    lineWidth: 1
                )

            switch stage {
            case .recording:
                WaveformBars(
                    levels: recorder.levels,
                    tint: theme.accent,
                    idleTint: theme.textSecondary,
                    barCount: 34,
                    maxHeight: 70
                )
                .padding(.horizontal, 22)
            case .review:
                WaveformBars(
                    levels: capturedLevels,
                    tint: theme.accent,
                    idleTint: theme.textSecondary,
                    barCount: 34,
                    maxHeight: 70
                )
                .padding(.horizontal, 22)
            case .idle:
                VStack(spacing: 8) {
                    WaveformBars(
                        levels: [],
                        tint: theme.accent,
                        idleTint: (existingURL != nil ? theme.accent.opacity(0.65) : theme.textSecondary.opacity(0.5)),
                        usePlaceholder: true,
                        barCount: 34,
                        maxHeight: 50
                    )
                    .padding(.horizontal, 22)
                    Text(existingURL != nil ? "Saved take · preview it below" : "Up to 3 seconds")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
            }
        }
        .frame(height: 118)
    }

    // MARK: - Status

    @ViewBuilder
    private var statusArea: some View {
        VStack(spacing: 8) {
            switch stage {
            case .recording:
                Text("\(TimeFormat.clock(recorder.elapsed)) / 0:03")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.accent)
                    .accessibilityIdentifier("recordingTimer")
                ProgressView(value: min(recorder.elapsed, VoiceRecorder.maxDuration), total: VoiceRecorder.maxDuration)
                    .tint(theme.accent)
                    .frame(width: 180)
                Text("Tap stop when you're done — recording stops on its own at 3 seconds.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)
            case .review:
                Text("Preview your take, or save it and keep going.")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)
            case .idle:
                if let message {
                    Text(message)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.destructive)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 34)
                        .accessibilityIdentifier("recorderMessage")
                } else {
                    Text(existingURL != nil
                         ? "Tap to record a new take, or preview the saved one below."
                         : "Tap the mic and say the word clearly. Silence before and after it is trimmed.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 34)
                }
            }
        }
        .frame(minHeight: 72, alignment: .center)
    }

    // MARK: - Controls

    @ViewBuilder
    private var controlArea: some View {
        switch stage {
        case .idle:
            VStack(spacing: 12) {
                RecordCircleButton(isRecording: false, theme: theme) {
                    beginRecording()
                }
                .accessibilityIdentifier("recordButton")
                .accessibilityLabel(existingURL != nil ? "Record a new take" : "Record")
                .disabled(isPreparing)

                Text(existingURL != nil ? "Tap to re-record" : "Tap to record")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textSecondary)

                if let existingURL {
                    HStack(spacing: 10) {
                        Button {
                            Haptics.selection()
                            player.toggle(url: existingURL)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isPreviewingExisting ? "stop.fill" : "play.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(isPreviewingExisting ? "Stop" : "Play saved take")
                            }
                        }
                        .buttonStyle(CompactGlassButtonStyle(theme: theme))
                        .accessibilityIdentifier("previewExistingButton")

                        Button {
                            showDeleteDialog = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text("Delete")
                            }
                        }
                        .buttonStyle(CompactGlassButtonStyle(theme: theme, tint: theme.destructive))
                        .accessibilityIdentifier("deleteRecordingButton")
                    }
                }
            }

        case .recording:
            VStack(spacing: 12) {
                RecordCircleButton(isRecording: true, theme: theme) {
                    stopRecording()
                }
                .accessibilityIdentifier("recordButton")
                .accessibilityLabel("Stop recording")

                Text("Tap to stop")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }

        case .review:
            HStack(spacing: 10) {
                Button {
                    guard let pendingURL else { return }
                    Haptics.selection()
                    player.toggle(url: pendingURL)
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: isPreviewingPending ? "stop.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text(isPreviewingPending ? "Stop" : "Preview")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(theme.textPrimary)
                    .frame(width: 70, height: 62)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.075)))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("previewTakeButton")
                .accessibilityLabel(isPreviewingPending ? "Stop preview" : "Preview take")

                Button {
                    retake()
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 15, weight: .bold))
                        Text("Retake")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(theme.textPrimary)
                    .frame(width: 70, height: 62)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.075)))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("retakeButton")
                .accessibilityLabel("Retake")

                Button {
                    saveTake()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .heavy))
                        Text("Save")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme, height: 62, cornerRadius: 20))
                .accessibilityIdentifier("saveTakeButton")
                .accessibilityLabel("Save recording")
            }
            .padding(.horizontal, 24)
        }
    }

    // MARK: - Recording flow

    private func beginRecording() {
        guard !isPreparing, stage != .recording else { return }
        message = nil
        player.stop()
        isPreparing = true

        Task {
            let granted = await recorder.requestPermission()
            guard granted else {
                isPreparing = false
                showPermissionAlert = true
                return
            }

            let url = library.makeTempURL(ext: "m4a")
            do {
                try recorder.start(url: url)
                isPreparing = false
                stage = .recording
                Haptics.impact(.medium)
            } catch {
                isPreparing = false
                message = (error as? LocalizedError)?.errorDescription
                    ?? "Couldn't start recording. Check your microphone and try again."
                Haptics.notify(.error)
            }
        }
    }

    private func stopRecording() {
        guard stage == .recording else { return }
        recorder.stopRecording()
    }

    private func handleRecordingFinished(url: URL, duration: TimeInterval) {
        capturedLevels = recorder.levels

        guard duration >= VoiceRecorder.minimumDuration else {
            try? FileManager.default.removeItem(at: url)
            pendingURL = nil
            capturedLevels = []
            stage = .idle
            message = "That was very short. Hold on a moment longer and try again."
            Haptics.notify(.warning)
            return
        }

        pendingURL = url
        message = nil
        stage = .review
        Haptics.notify(.success)
    }

    private func retake() {
        player.stop()
        if let pendingURL {
            try? FileManager.default.removeItem(at: pendingURL)
        }
        pendingURL = nil
        capturedLevels = []
        message = nil
        stage = .idle
        beginRecording()
    }

    private func saveTake() {
        guard let pendingURL else { return }
        player.stop()

        do {
            try library.install(from: pendingURL, forKey: wordID)
            self.pendingURL = nil
            capturedLevels = []
            message = nil
            Haptics.notify(.success)

            if autoAdvance, let next = library.nextMissingWord(after: wordID, in: order.words) {
                withAnimation(.snappy(duration: 0.28)) {
                    wordID = next.id
                    stage = .idle
                }
            } else {
                dismiss()
            }
        } catch {
            message = "Couldn't save that recording. Please try again."
            Haptics.notify(.error)
        }
    }

    private func deleteExisting() {
        player.stop()
        library.remove(key: wordID)
        capturedLevels = []
        message = nil
        Haptics.notify(.warning)
    }

    private func closeSheet() {
        if recorder.isRecording {
            recorder.cancel()
        }
        player.stop()
        dismiss()
    }

    private func cleanupOnDisappear() {
        recorder.onFinish = nil
        if recorder.isRecording {
            recorder.cancel()
        }
        if let pendingURL {
            try? FileManager.default.removeItem(at: pendingURL)
            self.pendingURL = nil
        }
        player.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - Supporting views

private struct RecordCircleButton: View {
    let isRecording: Bool
    let theme: AppTheme
    let action: () -> Void

    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRecording {
                    Circle()
                        .stroke(theme.destructive.opacity(0.45), lineWidth: 2)
                        .frame(width: 104, height: 104)
                        .scaleEffect(pulse ? 1.18 : 0.98)
                        .opacity(pulse ? 0 : 0.85)
                    Circle()
                        .fill(theme.destructive.opacity(0.14))
                        .frame(width: 104, height: 104)
                } else {
                    Circle()
                        .fill(theme.accent.opacity(0.14))
                        .frame(width: 104, height: 104)
                }

                Circle()
                    .fill(isRecording ? AnyShapeStyle(theme.destructive) : AnyShapeStyle(theme.accentGradient))
                    .frame(width: 78, height: 78)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    .shadow(
                        color: (isRecording ? theme.destructive : theme.accent).opacity(0.4),
                        radius: 20,
                        x: 0,
                        y: 8
                    )

                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(isRecording ? Color.white : theme.onAccent)
            }
            .frame(width: 116, height: 116)
            .contentShape(Circle())
        }
        .buttonStyle(PressableCardStyle())
        .onAppear { updatePulse() }
        .onChange(of: isRecording) { _, _ in updatePulse() }
    }

    private func updatePulse() {
        if isRecording {
            pulse = false
            withAnimation(.easeOut(duration: 1.25).repeatForever(autoreverses: false)) {
                pulse = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                pulse = false
            }
        }
    }
}

private struct CompactGlassButtonStyle: ButtonStyle {
    let theme: AppTheme
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .bold, design: .rounded))
            .foregroundStyle(tint ?? theme.textPrimary)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.075)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
