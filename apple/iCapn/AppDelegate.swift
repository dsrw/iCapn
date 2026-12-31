import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default", sessionRole: session.role)
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        #if targetEnvironment(macCatalyst)
        scene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 560)
        if let titlebar = scene.titlebar {
            titlebar.titleVisibility = .hidden
            titlebar.toolbarStyle = .unified
        }
        #endif
        let window = UIWindow(windowScene: scene)
        let nav = UINavigationController(rootViewController: EditorViewController())
        window.rootViewController = nav
        window.overrideUserInterfaceStyle = .dark          // (the editor's dark)
        window.tintColor = UIColor(red: 0.659, green: 1.0, blue: 0.376, alpha: 1)   // the editor's accent (#a8ff60)
        window.makeKeyAndVisible()
        self.window = window
    }

    /// A turn of the phone, a half turn too (side to side: the safe area the same, so nothing's laid out
    /// again, but the notch is at the other side: `obstructedSides`).
    func windowScene(_ windowScene: UIWindowScene, didUpdate previousCoordinateSpace: UICoordinateSpace,
                     interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
                     traitCollection previousTraitCollection: UITraitCollection) {
        guard windowScene.interfaceOrientation != previousInterfaceOrientation else { return }
        NotificationCenter.default.post(name: .icapTurned, object: windowScene)
    }
}

extension Notification.Name {
    static let icapTurned = Notification.Name("icapTurned")
}
