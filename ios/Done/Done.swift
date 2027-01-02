import Foundation
import HotwireNative
import UIKit

/// Where the app finds Done, and the places its tab bar leads to.
///
/// The address is a build setting, not a constant here: a debug build talks to
/// the Rails server on this Mac and a release build to production. See
/// Config/Debug.xcconfig and Config/Release.xcconfig.
enum Done {
    static let baseURL: URL = {
        guard let address = Bundle.main.object(forInfoDictionaryKey: "DoneBaseURL") as? String,
              let url = URL(string: address), url.host != nil
        else {
            fatalError("DoneBaseURL is missing from Info.plist or is not an address.")
        }

        return url
    }()

    static func url(_ path: String) -> URL { baseURL.appendingPathComponent(path) }
}

extension HotwireTab {
    /// The four places people go most, then everything else behind Menu — the
    /// page the web keeps in its masthead dropdown.
    ///
    /// The ids are written out because the tab bar is rebuilt on every
    /// sign-in, and a tab should be the same tab each time.
    static let all: [HotwireTab] = [
        HotwireTab(id: "todo", title: "To do", image: UIImage(systemName: "checklist"), url: Done.url("dashboard")),
        HotwireTab(id: "done", title: "Done", image: UIImage(systemName: "checkmark.circle"), url: Done.url("tasks")),
        HotwireTab(id: "projects", title: "Projects", image: UIImage(systemName: "folder"), url: Done.url("projects")),
        HotwireTab(id: "team", title: "Team", image: UIImage(systemName: "person.2"), url: Done.url("people")),
        HotwireTab(id: "menu", title: "Menu", image: UIImage(systemName: "line.3.horizontal"), url: Done.url("menu"))
    ]
}
