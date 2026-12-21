import Foundation

/// Launch-argument helpers used for screenshots, demos and UI tests. The flags
/// are compiled out of release builds, so shipping builds ignore them.
///
/// Supported flags (DEBUG only):
///   --reset                      clear defaults and recordings before launch
///   --sample                     fill missing words with the sample voice
///   --pro                        unlock Pro for this launch
///   --tab <count|voice|settings> initial tab
///   --theme <id>                 midnight | indigo | lavender | arctic
///   --mode <end|duration>        range mode used when Pro is unlocked
///   --direction <up|down>        count up or count down
///   --start <n> / --end <n>      initial start and end numbers
///   --sheet <paywall|rangeStart|rangeEnd|duration|recorder>
///   --word <id>                  word shown in the recorder sheet
///   --guided                     guided (auto-advance) recorder in counting order
///   --fullscreen                 open the number-only fullscreen view
///   --landscape                  rotate the fullscreen view to landscape
///   --autostart                  begin counting after launch
@MainActor
enum DebugBootstrap {
    #if DEBUG
    private static let launchArguments = ProcessInfo.processInfo.arguments

    static func flag(_ name: String) -> Bool {
        launchArguments.contains(name)
    }

    static func value(after name: String) -> String? {
        guard let index = launchArguments.firstIndex(of: name),
              launchArguments.indices.contains(index + 1) else { return nil }
        return launchArguments[index + 1]
    }

    static var shouldLoadSample: Bool { flag("--sample") }

    /// Clears persisted state before any manager is created. Only acts when
    /// `--reset` is passed.
    static func prepareIfNeeded() {
        guard flag("--reset") else { return }
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        UserDefaults.standard.synchronize()
        let fileManager = FileManager.default
        if let support = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        ) {
            try? fileManager.removeItem(at: support.appendingPathComponent("CountingMyself", isDirectory: true))
        }
    }

    static func applyLaunchOptions(router: AppRouter, settings: AppSettings, themes: ThemeManager) {
        if let rawTab = value(after: "--tab"), let tab = AppTab(rawValue: rawTab) {
            router.tab = tab
        }
        if let themeID = value(after: "--theme") {
            themes.select(themeID)
        }
        if let rawMode = value(after: "--mode"), let mode = CountMode(rawValue: rawMode) {
            settings.countMode = mode
        }
        if let rawDirection = value(after: "--direction"), let direction = CountDirection(rawValue: rawDirection) {
            settings.setDirection(direction)
        }
        if let rawStart = value(after: "--start"), let start = Int(rawStart) {
            settings.setStart(start)
        }
        if let rawEnd = value(after: "--end"), let end = Int(rawEnd) {
            settings.setEnd(end)
        }
        router.debugAutoStart = flag("--autostart")
    }

    static var wantsFullscreen: Bool { flag("--fullscreen") }

    static func presentLaunchSheetIfNeeded(router: AppRouter, library: VoiceLibrary) async {
        guard let sheet = value(after: "--sheet") else { return }
        try? await Task.sleep(nanoseconds: 450_000_000)
        switch sheet {
        case "paywall":
            router.showPaywall = true
        case "rangeStart":
            router.rangeField = .start
        case "rangeEnd":
            router.rangeField = .end
        case "duration":
            router.showDurationEditor = true
        case "recorder":
            let guided = flag("--guided")
            let order: RecorderOrder = guided ? .counting : .grouped
            let wordID = value(after: "--word")
                ?? library.nextMissingWordForDebug(order: order)?.id
                ?? order.words.first?.id
                ?? "digit_0"
            router.recordingTarget = RecorderTarget(wordID: wordID, autoAdvance: guided, order: order)
        default:
            break
        }
    }
    #else
    static func flag(_ name: String) -> Bool { false }
    static func value(after name: String) -> String? { nil }
    static var shouldLoadSample: Bool { false }
    static var wantsFullscreen: Bool { false }
    static func prepareIfNeeded() {}
    static func applyLaunchOptions(router: AppRouter, settings: AppSettings, themes: ThemeManager) {}
    static func presentLaunchSheetIfNeeded(router: AppRouter, library: VoiceLibrary) async {}
    #endif
}

#if DEBUG
private extension VoiceLibrary {
    func nextMissingWordForDebug(order: RecorderOrder) -> CountingWord? {
        order.words.first { !contains($0.id) }
    }
}
#endif
