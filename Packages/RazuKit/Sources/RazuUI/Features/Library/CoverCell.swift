#if os(iOS)
import UIKit

/// A cover with one or two lines under it: shelves on Home, grid items in Library.
final class CoverCell: UICollectionViewCell {
    private let artwork = ArtworkView(cornerRadius: Theme.Radius.shelfArtwork)
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferredFont(forTextStyle: .subheadline)
        titleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.font = .preferredFont(forTextStyle: .footnote)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [artwork, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.setCustomSpacing(Theme.Spacing.small, after: artwork)
        contentView.addSubview(stack)
        stack.pinEdges(to: contentView)
        artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// `round` draws the cover as a circle, the convention for artists.
    func configure(title: String, subtitle: String?, artworkURL: URL?, round: Bool = false, placeholderSymbol: String = "music.note") {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        titleLabel.textAlignment = round ? .center : .natural
        subtitleLabel.textAlignment = titleLabel.textAlignment
        artwork.setArtwork(artworkURL)
        if artworkURL == nil {
            artwork.image = UIImage(
                systemName: placeholderSymbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 32, weight: .light)
            )
            artwork.contentMode = .center
        } else {
            artwork.contentMode = .scaleAspectFill
        }
        self.round = round
        setNeedsLayout()
        accessibilityLabel = [title, subtitle].compactMap(\.self).joined(separator: "，")
    }

    private var round = false

    override func layoutSubviews() {
        super.layoutSubviews()
        artwork.layer.cornerRadius = round ? artwork.bounds.width / 2 : Theme.Radius.shelfArtwork
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15) { self.artwork.alpha = self.isHighlighted ? 0.7 : 1 }
        }
    }
}
#endif
