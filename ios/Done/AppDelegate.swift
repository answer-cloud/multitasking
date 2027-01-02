import HotwireNative
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        configureHotwire()
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    private func configureHotwire() {
        // Which pages are forms, and which are for somebody signed out. The
        // rules ship inside the app; nothing is fetched.
        Hotwire.loadPathConfiguration(from: [
            .file(Bundle.main.url(forResource: "path-configuration", withExtension: "json")!)
        ])

        // The library adds "Hotwire Native iOS" after this, which is what the
        // server's `hotwire_native_app?` looks for.
        Hotwire.config.applicationUserAgentPrefix = "Done iOS;"
        Hotwire.config.backButtonDisplayMode = .minimal
        Hotwire.config.defaultViewController = { WebViewController(url: $0) }

        #if DEBUG
        Hotwire.config.debugLoggingEnabled = true
        #endif
    }
}
