#if os(iOS)
import RazuPlayback
import UIKit

/// The mini player: cover, title, artist, play/pause and next. Lives in the tab bar's
/// bottom accessory on iOS 26 and in a floating bar above the tab bar before that.
///
/// `layoutSubviews` reads the observable player, so UIKit's observation tracking keeps it current.
final class MiniPlayerView: UIView {
    private let player: PlayerController
    let artwork = ArtworkView(cornerRadius: Theme.Radius.miniArtwork)
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let onTap: () -> Void

    init(player: PlayerController, onTap: @escaping () -> Void) {
        self.player = player
        self.onTap = onTap
        super.init(frame: .zero)

        titleLabel.font = .preferred(.subheadline, weight: .semibold)
        artistLabel.font = .preferredFont(forTextStyle: .footnote)
        artistLabel.textColor = .secondaryLabel
        for label in [titleLabel, artistLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.maximumContentSizeCategory = .accessibilityMedium
        }

        var configuration = UIButton.Configuration.plain()
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 20, weight: .semibold)
        configuration.baseForegroundColor = .label
        playButton.configuration = configuration
        playButton.addAction(UIAction { [weak self] _ in self?.player.togglePlayPause() }, for: .primaryActionTriggered)
        nextButton.configuration = configuration
        nextButton.configuration?.image = UIImage(systemName: "forward.fill")
        nextButton.accessibilityLabel = "下一首"
        nextButton.addAction(UIAction { [weak self] _ in self?.player.next() }, for: .primaryActionTriggered)

        let labels = UIStackView(arrangedSubviews: [titleLabel, artistLabel])
        labels.axis = .vertical
        let row = UIStackView(arrangedSubviews: [artwork, labels, playButton, nextButton])
        row.alignment = .center
        row.spacing = Theme.Spacing.medium
        row.setCustomSpacing(0, after: playButton)
        addSubview(row)
        row.pinEdges(to: self, insets: .init(top: 6, leading: 10, bottom: 6, trailing: 8))
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 36),
            artwork.heightAnchor.constraint(equalToConstant: 36),
        ])
        for button in [playButton, nextButton] {
            button.setContentHuggingPriority(.required, for: .horizontal)
        }

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        labels.isAccessibilityElement = true
        labels.accessibilityTraits = .button
        labels.accessibilityHint = "打开正在播放"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func tapped() {
        onTap()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let current = player.queue.current
        titleLabel.text = current?.track.title ?? "未在播放"
        // Spec §7: say in place when a song can't play on any source.
        if case .failed = player.state {
            artistLabel.text = "这首歌在所有来源都放不了"
            artistLabel.textColor = .systemOrange
        } else {
            artistLabel.text = current?.track.artist
            artistLabel.textColor = .secondaryLabel
        }
        artistLabel.isHidden = current == nil
        artwork.setArtwork(player.currentVariant?.artworkURL ?? current?.candidates.lazy.compactMap(\.artworkURL).first)
        let isPlaying = player.state == .playing || player.state == .loading
        playButton.configuration?.image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill")
        playButton.accessibilityLabel = isPlaying ? "暂停" : "播放"
        playButton.isEnabled = current != nil
        nextButton.isEnabled = current != nil
        titleLabel.superview?.accessibilityLabel = [titleLabel.text, artistLabel.text].compactMap(\.self).joined(separator: "，")
    }
}
#endif
