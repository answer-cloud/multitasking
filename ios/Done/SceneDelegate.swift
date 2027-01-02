import HotwireNative
import UIKit
import WebKit

/// The window shows one of two things, and the server decides which.
///
/// Signed in, it is the tab bar: five stacks of Done's own pages. Signed out,
/// it is the front door: one stack that starts at the sign-in form.
///
/// Nothing here knows whether anybody is signed in. Rails does, and says so
/// the only way it can: by where it sends a visit. A visit that lands on the
/// sign-in form means nobody is; a visit that leaves the front door for a
/// page of the app means somebody now is. The path configuration names those
/// pages with an `audience`, and `handle(proposal:from:)` swaps the window
/// when a proposal is for the side it is not showing.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private var tabs: HotwireTabBarController?
    private var frontDoor: Navigator?
    private var isSwapping = false

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        // Done has no accent colour: the ink is the accent.
        window.tintColor = .label
        window.rootViewController = blankViewController()
        window.makeKeyAndVisible()
        self.window = window

        showFirstScreen()
    }

    // MARK: - The two sides

    /// A phone that holds no cookie of ours has nobody signed in, so it starts
    /// at the front door rather than drawing a tab bar only to take it away.
    /// Any cookie at all and the tabs go up, and the server has the last word.
    private func showFirstScreen() {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            let host = Done.baseURL.host ?? ""
            let known = cookies.contains { host.hasSuffix($0.domain.trimmingCharacters(in: ["."])) }

            if known {
                self?.showTabs()
            } else {
                self?.showFrontDoor(at: Done.url("users/sign_in"))
            }
        }
    }

    /// Always a new tab bar. Whatever the old one held belonged to whoever was
    /// signed in before.
    private func showTabs() {
        let tabs = HotwireTabBarController(navigatorDelegate: self, lazyLoadTabs: true)

        frontDoor = nil
        self.tabs = tabs
        window?.rootViewController = tabs
        tabs.load(HotwireTab.all)
    }

    private func showFrontDoor(at url: URL) {
        let navigator = Navigator(configuration: .init(name: "front-door", startLocation: url), delegate: self)

        tabs = nil
        frontDoor = navigator
        window?.rootViewController = navigator.rootViewController
        navigator.start()
    }

    private func blankViewController() -> UIViewController {
        let viewController = UIViewController()
        viewController.view.backgroundColor = .systemBackground
        return viewController
    }
}

extension SceneDelegate: NavigatorDelegate {
    func handle(proposal: VisitProposal, from navigator: Navigator) -> ProposalResult {
        let audience = proposal.properties["audience"] as? String

        if tabs != nil, audience == "signed_out" {
            swap { $0.showFrontDoor(at: proposal.url) }
            return .reject
        }

        // A page with no audience is a page of the app. "anyone" is not: the
        // terms and the privacy page open on either side without changing it.
        if frontDoor != nil, audience == nil {
            swap { $0.showTabs() }
            return .reject
        }

        if let tabs, let tab = tab(for: proposal.url), tabs.navigator(for: tab) !== navigator {
            show(tab, in: tabs, leaving: navigator)
            return .reject
        }

        return .accept
    }

    /// The pages link to each other as the web's do: the Done pile has a way
    /// back to the list, the list a way on to the pile. Here each of those is
    /// a tab, so the link goes to the tab instead of stacking a second copy
    /// of it on top of this one.
    private func tab(for url: URL) -> HotwireTab? {
        HotwireTab.all.first { $0.url.path == url.path }
    }

    private func show(_ tab: HotwireTab, in tabs: HotwireTabBarController, leaving navigator: Navigator) {
        guard let index = HotwireTab.all.firstIndex(of: tab), let destination = tabs.navigator(for: tab) else { return }

        // A form that sent us here did so from a sheet, and is finished with it.
        navigator.rootViewController.dismiss(animated: true)
        tabs.selectedIndex = index

        // Choosing a tab in code does not tell the tab bar's delegate, which
        // is what would have loaded a tab nobody had opened yet.
        if destination.rootViewController.viewControllers.isEmpty {
            destination.start()
        }
    }

    /// Rails answers the app with 401, not a redirect, when a page is asked
    /// for and nobody is signed in — see AuthenticationFailure in the Rails
    /// app for why. Anything else that goes wrong is shown on the page, with
    /// a way to try again, as the library would have done.
    func visitableDidFailRequest(_ visitable: Visitable, error: HotwireNativeError, retryHandler: RetryBlock?) {
        if case .http(.client(.unauthorized)) = error {
            swap { $0.showFrontDoor(at: Done.url("users/sign_in")) }
        } else if let errorPresenter = visitable as? ErrorPresenter {
            errorPresenter.presentError(error, retryHandler: retryHandler)
        }
    }

    /// A form went in on one tab, so what the other tabs show may be out of
    /// date — the task ticked on To do belongs on Done now. Each of them
    /// reloads the next time it is looked at.
    func formSubmissionDidFinish(at url: URL) {
        guard let tabs else { return }

        let active = tabs.activeNavigator

        for tab in HotwireTab.all {
            guard let navigator = tabs.navigator(for: tab), navigator !== active else { continue }
            // A tab nobody has opened yet has nothing to go stale.
            guard !navigator.rootViewController.viewControllers.isEmpty else { continue }

            navigator.session.markContentAsStale()
        }
    }

    /// The navigator asking is in the middle of routing, and swapping the
    /// window lets go of it. So the swap waits for it to finish — and only
    /// the first of several proposals in one turn gets to make it.
    private func swap(_ change: @escaping (SceneDelegate) -> Void) {
        guard !isSwapping else { return }

        isSwapping = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            self.isSwapping = false
            change(self)
        }
    }
}
