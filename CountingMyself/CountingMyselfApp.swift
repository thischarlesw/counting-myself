import SwiftUI

@main
struct CountingMyselfApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var settings: AppSettings
    @State private var themes: ThemeManager
    @State private var library: VoiceLibrary
    @State private var purchases: PurchaseManager
    @State private var engine: CountEngine
    @State private var sampleVoice: SampleVoiceService
    @State private var router: AppRouter

    init() {
        // Must run before any manager reads UserDefaults or the recordings
        // folder (DEBUG `--reset` only).
        DebugBootstrap.prepareIfNeeded()

        let settings = AppSettings()
        let themes = ThemeManager()
        let library = VoiceLibrary()
        let purchases = PurchaseManager()
        let engine = CountEngine()
        let sampleVoice = SampleVoiceService()
        let router = AppRouter()

        DebugBootstrap.applyLaunchOptions(router: router, settings: settings, themes: themes)
        #if DEBUG
        if DebugBootstrap.flag("--pro") {
            purchases.setDebugUnlocked(true)
        }
        #endif

        _settings = State(initialValue: settings)
        _themes = State(initialValue: themes)
        _library = State(initialValue: library)
        _purchases = State(initialValue: purchases)
        _engine = State(initialValue: engine)
        _sampleVoice = State(initialValue: sampleVoice)
        _router = State(initialValue: router)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(themes)
                .environment(library)
                .environment(purchases)
                .environment(engine)
                .environment(sampleVoice)
                .environment(router)
        }
    }
}
