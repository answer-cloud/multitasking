import HotwireNative
import UIKit

/// A page of Done. The library's own view controller, with one addition: a
/// page that came up as a sheet gets a cross to close it.
///
/// The library can add a button of its own, but it is the system's "done",
/// which iOS draws as a tick — and a tick on a form reads as "save". The cross
/// only ever closes.
final class WebViewController: HotwireWebViewController {
    override func viewDidLoad() {
        super.viewDidLoad()

        guard presentingViewController != nil else { return }

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [unowned self] _ in dismiss(animated: true) }
        )
    }
}
