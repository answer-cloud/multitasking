import UIKit
import UserNotifications
import WebKit

/// Notifications: asking for them, telling Rails which phone this is, and
/// saying where a tapped one wants to go.
///
/// The app never posts its push token. The token arrives here, in the app's
/// own code, while the session that says who is signed in lives in the web
/// view's cookies, where this code cannot use it. So the token is left in a
/// cookie beside the session, and Rails reads it from the next page the web
/// view asks for — see PushDevice in the Rails app.
final class Notifications: NSObject {
    static let shared = Notifications()

    /// Who to tell when a notification is tapped. A tap can launch the app,
    /// so one that comes before anybody is listening waits here.
    var onOpen: ((URL) -> Void)? {
        didSet {
            guard let onOpen, let waiting else { return }

            self.waiting = nil
            onOpen(waiting)
        }
    }

    private var waiting: URL?

    func start() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asked once somebody is signed in, never at the front door: there is
    /// nothing to be notified of until there is a list. iOS shows its question
    /// the first time only, so this is safe to call on every sign-in and
    /// launch — and it should be, because Apple may have issued a new token.
    func enable() {
        // A build signed without notifications has nothing to ask for.
        guard Self.environment != nil else { return }

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }

            DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    func register(deviceToken: Data) {
        guard let environment = Self.environment else { return }

        let token = deviceToken.map { String(format: "%02x", $0) }.joined()

        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: "push_device",
            .value: "\(environment):\(token)",
            .domain: Done.baseURL.host ?? "",
            .path: "/",
            .expires: Date().addingTimeInterval(365 * 24 * 60 * 60)
        ]
        if Done.baseURL.scheme == "https" { properties[.secure] = "TRUE" }

        guard let cookie = HTTPCookie(properties: properties) else { return }

        DispatchQueue.main.async { WKWebsiteDataStore.default().httpCookieStore.setCookie(cookie) }
    }

    /// Which of Apple's two push services issues this build's token. Rails has
    /// to send through the same one, and only the app knows.
    ///
    /// It is not a matter of debug or release. A build signed for development
    /// gets a sandbox token whichever way it was compiled, and says so in the
    /// provisioning profile it carries. A build from TestFlight or the App
    /// Store carries no profile at all, and its token is a production one.
    ///
    /// Nil for a build whose profile does not mention notifications: one
    /// signed by a free Apple team, which cannot have them. See ios/README.md.
    private static let environment: String? = {
        #if targetEnvironment(simulator)
        return "sandbox"
        #else
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              // The profile is a signed envelope around a property list, and
              // not text all the way through. Latin-1 reads any byte.
              let profile = try? String(contentsOf: url, encoding: .isoLatin1)
        else { return "production" }

        guard let key = profile.range(of: "<key>aps-environment</key>"),
              let open = profile.range(of: "<string>", range: key.upperBound..<profile.endIndex),
              let close = profile.range(of: "</string>", range: open.upperBound..<profile.endIndex)
        else { return nil }

        return profile[open.upperBound..<close.lowerBound] == "development" ? "sandbox" : "production"
        #endif
    }()
}

extension Notifications: UNUserNotificationCenterDelegate {
    /// With the app open a notification is still shown. The list on screen
    /// updates by itself, but nobody is promised to be looking at the list.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        defer { completionHandler() }

        // A path and never an address: a notification opens a page of Done and
        // nothing else, whatever it says.
        guard let path = response.notification.request.content.userInfo["path"] as? String,
              path.hasPrefix("/"), !path.hasPrefix("//"),
              let url = URL(string: path, relativeTo: Done.baseURL)?.absoluteURL,
              url.host == Done.baseURL.host
        else { return }

        DispatchQueue.main.async {
            if let onOpen = self.onOpen {
                onOpen(url)
            } else {
                self.waiting = url
            }
        }
    }
}
