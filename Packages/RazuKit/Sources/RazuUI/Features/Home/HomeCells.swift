#if os(iOS)
import RazuCore
import UIKit

/// The first thing a new user sees: what Razu is, in two sentences.
final class WelcomeCell: UICollectionViewCell {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let title = UILabel()
        title.text = "把你的音乐放在一起"
        title.font = .preferred(.title2, weight: .bold)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        let body = UILabel()
        body.text = "网易云、Apple Music 和手机里的歌，在 Razu 里是同一个资料库。同一首歌有多个来源时，挑音质最好的那个放。先连上一个来源吧。"
        body.font = .preferredFont(forTextStyle: .body)
        body.adjustsFontForContentSizeCategory = true
        body.textColor = .secondaryLabel
        body.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [title, body])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.small
        contentView.addSubview(stack)
        stack.pinEdges(to: contentView, insets: .init(top: 4, leading: 0, bottom: 4, trailing: 0))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

/// A material card that opens a source's setup sheet.
final class ConnectCell: UICollectionViewCell {
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let background = UIView()
        background.backgroundColor = .secondarySystemBackground
        background.roundCorners(Theme.Radius.card)
        backgroundView = background
        let selected = UIView()
        selected.backgroundColor = .systemFill
        selected.roundCorners(Theme.Radius.card)
        selectedBackgroundView = selected

        icon.contentMode = .scaleAspectFit
        icon.tintColor = .tintColor
        icon.preferredSymbolConfiguration = .init(textStyle: .title2)
        titleLabel.font = .preferred(.headline, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        let chevron = UIImageView(image: UIImage(systemName: "chevron.forward"))
        chevron.tintColor = .tertiaryLabel
        chevron.preferredSymbolConfiguration = .init(textStyle: .footnote, scale: .medium)
        chevron.contentMode = .scaleAspectFit
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        let labels = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        labels.axis = .vertical
        labels.spacing = 2
        let row = UIStackView(arrangedSubviews: [icon, labels, chevron])
        row.spacing = Theme.Spacing.medium
        row.alignment = .center
        contentView.addSubview(row)
        row.pinEdges(to: contentView, insets: .init(top: 14, leading: 16, bottom: 14, trailing: 16))
        icon.widthAnchor.constraint(equalToConstant: 32).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(_ kind: SourceKind) {
        icon.image = UIImage(systemName: kind.symbolName)
        icon.tintColor = kind.symbolTint
        titleLabel.text = kind.connectPrompt
        detailLabel.text = kind.connectDetail
        accessibilityLabel = "\(kind.connectPrompt)，\(kind.connectDetail)"
    }
}

/// "继续播放": one of the three places cover colour is allowed to show (spec §0).
/// The cover's main colour at ~35% over a thin material, the same recipe in light and dark.
final class ContinueCell: UICollectionViewCell {
    struct Model: Hashable {
        var title: String
        var subtitle: String
        var artworkURL: URL?
        var isPlaying: Bool
    }

    private let artwork = ArtworkView(cornerRadius: Theme.Radius.miniArtwork)
    private let captionLabel = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let playIcon = UIImageView()
    private let tint = UIView()
    private var accent = UIColor.label

    override init(frame: CGRect) {
        super.init(frame: frame)
        let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        material.roundCorners(Theme.Radius.card)
        material.contentView.addSubview(tint)
        tint.pinEdges(to: material.contentView)
        backgroundView = material

        captionLabel.text = "继续播放"
        captionLabel.font = .preferred(.footnote, weight: .semibold)
        captionLabel.textColor = .secondaryLabel
        titleLabel.font = .preferred(.title3, weight: .semibold)
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.textColor = .secondaryLabel
        for label in [captionLabel, titleLabel, subtitleLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
        playIcon.setContentHuggingPriority(.required, for: .horizontal)

        let labels = UIStackView(arrangedSubviews: [captionLabel, titleLabel, subtitleLabel])
        labels.axis = .vertical
        labels.spacing = 2
        let row = UIStackView(arrangedSubviews: [artwork, labels, playIcon])
        row.spacing = Theme.Spacing.medium
        row.alignment = .center
        contentView.addSubview(row)
        row.pinEdges(to: contentView, insets: .init(top: 14, leading: 14, bottom: 14, trailing: 16))
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 72),
            artwork.heightAnchor.constraint(equalToConstant: 72),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(_ model: Model) {
        titleLabel.text = model.title
        subtitleLabel.text = model.subtitle
        accessibilityLabel = "继续播放 \(model.title)，\(model.subtitle)"
        if model.artworkURL != artwork.url {
            tint.backgroundColor = .clear
            accent = .label
        }
        updatePlayIcon(isPlaying: model.isPlaying)
        artwork.setArtwork(model.artworkURL) { [weak self] image in
            Task { [weak self] in
                let palette = await CoverPalette.extract(from: image)
                guard let self, let main = palette.colors.first else { return }
                tint.backgroundColor = main.adjusted(brightnessCap: 0.85, saturationScale: 1.2).withAlphaComponent(0.35)
                accent = main.adjusted(brightnessCap: 0.55, saturationScale: 1.2)
                updatePlayIcon(isPlaying: model.isPlaying)
            }
        }
    }

    /// A white disc with the triangle in the cover colour, identical in both appearances.
    private func updatePlayIcon(isPlaying: Bool) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 34, weight: .regular)
            .applying(UIImage.SymbolConfiguration(paletteColors: [accent, .white]))
        playIcon.image = UIImage(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill", withConfiguration: configuration)
        playIcon.layer.shadowColor = UIColor.black.cgColor
        playIcon.layer.shadowOpacity = 0.12
        playIcon.layer.shadowRadius = 6
        playIcon.layer.shadowOffset = CGSize(width: 0, height: 2)
    }
}

/// A shelf or section title, optionally with a small source caption.
final class SectionHeaderView: UICollectionReusableView {
    private let titleLabel = UILabel()
    private let captionLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferred(.title3, weight: .bold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.accessibilityTraits = .header
        captionLabel.font = .preferredFont(forTextStyle: .subheadline)
        captionLabel.adjustsFontForContentSizeCategory = true
        captionLabel.textColor = .secondaryLabel
        let stack = UIStackView(arrangedSubviews: [titleLabel, captionLabel])
        stack.spacing = Theme.Spacing.small
        stack.alignment = .firstBaseline
        addSubview(stack)
        stack.pinEdges(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(title: String, caption: String?) {
        titleLabel.text = title
        captionLabel.text = caption
        captionLabel.isHidden = caption == nil
    }
}
#endif
