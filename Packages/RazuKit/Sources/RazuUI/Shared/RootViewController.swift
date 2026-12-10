#if os(iOS)
import Observation
import RazuPlayback
import UIKit

/// The app shell (spec §2): two tabs, Home and Library, plus the separate search tab.
/// Settings open from the avatar on Home. The mini player sits in the tab bar's bottom
/// accessory on iOS 26, and in a floating bar above the tab bar on earlier systems.
@MainActor
public final class RootViewController: UITabBarController {
    private let context: AppContext
    private lazy var miniPlayer = MiniPlayerView(player: context.player) { [weak self] in
        self?.presentNowPlaying()
    }

    private let floatingBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private static let floatingBarHeight: CGFloat = 56

    public init(context: AppContext) {
        self.context = context
        super.init(nibName: nil, bundle: nil)
        tabs = [
            UITab(title: "首页", image: UIImage(systemName: "house"), identifier: "home") { _ in
                Self.navigation(HomeViewController(context: context))
            },
            UITab(title: "资料库", image: UIImage(systemName: "square.stack"), identifier: "library") { _ in
                Self.navigation(LibraryViewController(context: context))
            },
            UISearchTab { _ in
                Self.navigation(SearchViewController(context: context))
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func navigation(_ root: UIViewController) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        return navigation
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior = .onScrollDown
        } else {
            installFloatingBar()
        }
        updateMiniPlayerVisibility()
        context.audioSession.onRouteEvent = { [weak self] event in self?.routeChanged(event) }
    }

    /// Spec §6: only in the foreground, only for headphones, only when the route really changed.
    private func routeChanged(_ event: AudioSessionController.RouteEvent) {
        guard case let .connected(output) = event, output.isHeadphones, context.preferences.headphonePrompt,
              UIApplication.shared.applicationState == .active
        else { return }
        let isAppleMusic = context.player.currentVariant.flatMap { variant in
            context.registry[variant.sourceID]?.source.kind
        } == .appleMusic
        let content = HeadphonePill.Content(
            deviceName: output.name,
            connection: output.connectionName,
            eqStatus: isAppleMusic ? "EQ 不适用于 Apple Music" : "EQ 关闭",
            symbol: output.symbolName
        )
        Task { [weak self] in
            try? await Task.sleep(for: output.presentationDelay)
            guard let window = self?.view.window, UIApplication.shared.applicationState == .active else { return }
            HeadphonePill.show(content, in: window)
        }
    }

    /// The mini player appears once there is something to play, and stays.
    private func updateMiniPlayerVisibility() {
        let hasQueue = withObservationTracking {
            context.player.queue.current != nil
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.updateMiniPlayerVisibility() }
        }
        if #available(iOS 26, *) {
            if hasQueue, bottomAccessory == nil {
                setBottomAccessory(UITabAccessory(contentView: miniPlayer), animated: true)
            }
        } else {
            floatingBar.isHidden = !hasQueue
            for child in viewControllers ?? [] {
                child.additionalSafeAreaInsets.bottom = hasQueue ? Self.floatingBarHeight + 8 : 0
            }
        }
    }

    /// Before iOS 26: a rounded material bar floating just above the tab bar.
    private func installFloatingBar() {
        floatingBar.roundCorners(Theme.Radius.card)
        floatingBar.contentView.addSubview(miniPlayer)
        miniPlayer.pinEdges(to: floatingBar.contentView)
        floatingBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(floatingBar)
        NSLayoutConstraint.activate([
            floatingBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            floatingBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            floatingBar.bottomAnchor.constraint(equalTo: tabBar.topAnchor, constant: -8),
            floatingBar.heightAnchor.constraint(equalToConstant: Self.floatingBarHeight),
        ])
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard floatingBar.superview != nil else { return }
        view.bringSubviewToFront(floatingBar)
    }

    /// Jumps straight to a screen. Used by the screenshot UI test (`-RazuScreen`).
    public func open(screen: String) {
        switch screen {
        case "library":
            selectedTab = tabs.first { $0.identifier == "library" }
        case "playlist":
            selectedTab = tabs.first { $0.identifier == "library" }
            Task {
                guard let playlist = try? await context.store.playlists().first(where: { $0.kind == .razu }),
                      let navigation = selectedViewController as? UINavigationController
                else { return }
                navigation.pushViewController(TrackListViewController(content: .playlist(playlist), context: context), animated: false)
            }
        case "search":
            selectedTab = tabs.first { $0 is UISearchTab }
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                let search = (selectedViewController as? UINavigationController)?.viewControllers.first as? SearchViewController
                search?.show(query: "夜")
            }
        case "search-empty":
            selectedTab = tabs.first { $0 is UISearchTab }
        case "settings":
            present(SettingsViewController.makeSheet(context: context), animated: false)
        case "netease":
            Task {
                let source = try? await context.store.sources().first { $0.kind == .netease }
                present(SourceSetup.makeSheet(for: .netease, context: context, source: source), animated: false)
            }
        case "nowplaying":
            presentNowPlaying()
        case "nowplaying-lyrics", "nowplaying-queue":
            presentNowPlaying()
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                let segment: NowPlayingViewController.Segment = screen == "nowplaying-lyrics" ? .lyrics : .queue
                (presentedViewController as? NowPlayingViewController)?.setMode(.segments, segment: segment)
            }
        default:
            break
        }
    }

    func presentNowPlaying() {
        let controller = NowPlayingViewController(context: context)
        controller.modalPresentationStyle = .fullScreen
        // System zoom from the mini player's cover, with its interactive pull-down dismissal.
        // Only the cover mode dismisses; in segments mode a pull-down returns to the cover.
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak controller] _ in controller?.mode == .cover }
        controller.preferredTransition = .zoom(options: options) { [weak self] _ in
            self?.miniPlayer.artwork
        }
        present(controller, animated: true)
    }
}
#endif
