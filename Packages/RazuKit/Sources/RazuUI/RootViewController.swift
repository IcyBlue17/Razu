#if os(iOS)
import UIKit

/// Placeholder shell. The real navigation, mini player and onboarding come from the design work.
@MainActor
public final class RootViewController: UITabBarController {
    public init(context: AppContext) {
        super.init(nibName: nil, bundle: nil)
        tabs = [
            UITab(title: "资料库", image: UIImage(systemName: "music.note.list"), identifier: "library") { _ in
                UINavigationController(rootViewController: PlaylistsViewController(context: context))
            },
            UITab(title: "正在播放", image: UIImage(systemName: "play.circle"), identifier: "nowPlaying") { _ in
                NowPlayingViewController(player: context.player)
            },
            UITab(title: "来源", image: UIImage(systemName: "server.rack"), identifier: "sources") { _ in
                UINavigationController(rootViewController: SourcesViewController(context: context))
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
#endif
