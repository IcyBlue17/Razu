#if os(iOS)
import RazuPlayback
import UIKit

/// Placeholder transport controls. Reads `PlayerController` inside
/// `viewWillLayoutSubviews`, so UIKit's observation tracking refreshes it automatically.
final class NowPlayingViewController: UIViewController {
    private let player: PlayerController
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private lazy var playButton = UIButton(configuration: .filled(), primaryAction: UIAction { [weak self] _ in
        self?.player.togglePlayPause()
    })

    init(player: PlayerController) {
        self.player = player
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        titleLabel.font = .preferredFont(forTextStyle: .title2)
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0

        let controls = UIStackView(arrangedSubviews: [
            UIButton(primaryAction: UIAction(image: UIImage(systemName: "backward.fill")) { [weak self] _ in self?.player.previous() }),
            playButton,
            UIButton(primaryAction: UIAction(image: UIImage(systemName: "forward.fill")) { [weak self] _ in self?.player.next() }),
        ])
        controls.spacing = 24

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, controls])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        titleLabel.text = player.queue.current?.track.title ?? "未在播放"
        detailLabel.text = [player.queue.current?.track.artist, "\(player.state)"].compactMap(\.self).joined(separator: "\n")
        playButton.configuration?.image = UIImage(systemName: player.state == .playing ? "pause.fill" : "play.fill")
    }
}
#endif
