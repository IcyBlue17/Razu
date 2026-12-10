#if os(iOS)
import RazuPlayback
import UIKit

/// Placeholder mini player shown in the tab bar accessory: title plus play/pause.
final class MiniPlayerView: UIView {
    private let player: PlayerController
    private let titleLabel = UILabel()
    private lazy var playButton = UIButton(primaryAction: UIAction { [weak self] _ in
        self?.player.togglePlayPause()
    })

    init(player: PlayerController, onTap: @escaping () -> Void) {
        self.player = player
        super.init(frame: .zero)

        titleLabel.font = .preferredFont(forTextStyle: .subheadline)
        playButton.configuration = .plain()
        let stack = UIStackView(arrangedSubviews: [titleLabel, playButton])
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        self.onTap = onTap
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private var onTap: (() -> Void)?

    @objc private func tapped() {
        onTap?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.text = player.queue.current?.track.title ?? "未在播放"
        playButton.configuration?.image = UIImage(systemName: player.state == .playing ? "pause.fill" : "play.fill")
    }
}
#endif
