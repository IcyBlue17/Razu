#if os(iOS)
import UIKit

/// The app shell, following the design spec's navigation: two tabs (Home, Library), a
/// separate search button, settings behind the avatar on Home, and the mini player
/// merged into the tab bar. Screens are still placeholders; visuals come later.
@MainActor
public final class RootViewController: UITabBarController {
    private let context: AppContext
    private lazy var miniPlayer = MiniPlayerView(player: context.player) { [weak self] in
        self?.presentNowPlaying()
    }

    public init(context: AppContext) {
        self.context = context
        super.init(nibName: nil, bundle: nil)
        tabs = [
            UITab(title: "首页", image: UIImage(systemName: "house"), identifier: "home") { _ in
                UINavigationController(rootViewController: HomeViewController(context: context))
            },
            UITab(title: "资料库", image: UIImage(systemName: "square.stack"), identifier: "library") { _ in
                UINavigationController(rootViewController: PlaylistsViewController(context: context))
            },
            UISearchTab { _ in
                UINavigationController(rootViewController: SearchViewController(context: context))
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 26, *) {
            bottomAccessory = UITabAccessory(contentView: miniPlayer)
        }
    }

    private func presentNowPlaying() {
        let controller = NowPlayingViewController(player: context.player)
        controller.modalPresentationStyle = .pageSheet
        present(controller, animated: true)
    }
}
#endif
