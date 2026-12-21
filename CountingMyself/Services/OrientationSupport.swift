import UIKit

/// The app is portrait-first, but the Pro fullscreen number view may rotate to
/// landscape. SwiftUI's `App` lifecycle has no per-screen orientation hook, so
/// the app delegate asks this small holder for the current mask.
enum OrientationSupport {
    static var supportedOrientations: UIInterfaceOrientationMask = .portrait

    /// Lets the fullscreen view follow the device into landscape.
    static func allowLandscape() {
        supportedOrientations = .allButUpsideDown
        refreshWindows(requesting: nil)
    }

    /// Returns the rest of the app to portrait when fullscreen closes.
    static func lockPortrait() {
        supportedOrientations = .portrait
        refreshWindows(requesting: .portrait)
    }

    #if DEBUG
    /// Used by `--landscape` so screenshots and UI tests can start in landscape.
    static func forceLandscape() {
        supportedOrientations = .allButUpsideDown
        // Let UIKit apply the new mask to the presented controller first;
        // requesting a geometry update in the same run loop is rejected while
        // the hosting controller still reports portrait support.
        refreshWindows(requesting: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            refreshWindows(requesting: .landscape)
        }
    }
    #endif

    private static func refreshWindows(requesting mask: UIInterfaceOrientationMask?) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            var controller = windowScene.windows.first(where: \.isKeyWindow)?.rootViewController
                ?? windowScene.windows.first?.rootViewController
            var chain: [UIViewController] = []
            while let current = controller {
                chain.append(current)
                controller = current.presentedViewController
            }
            for item in chain {
                item.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if let mask {
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                    #if DEBUG
                    NSLog("CountingMyself orientation update failed: %@", String(describing: error))
                    #endif
                }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationSupport.supportedOrientations
    }
}
