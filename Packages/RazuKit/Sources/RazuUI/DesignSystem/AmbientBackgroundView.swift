#if os(iOS)
import UIKit

/// The Now Playing background: three large, very soft colour fields taken from the cover.
///
/// Changes cross-fade over 0.6s. With Reduce Transparency on, it becomes a flat colour.
final class AmbientBackgroundView: UIView {
    private let blobs = (0 ..< 3).map { _ in CAGradientLayer() }
    private let base = UIView()
    private(set) var palette = CoverPalette.fallback

    override init(frame: CGRect) {
        super.init(frame: frame)
        base.backgroundColor = CoverPalette.fallback.colors[2]
        addSubview(base)
        for blob in blobs {
            blob.type = .radial
            blob.startPoint = CGPoint(x: 0.5, y: 0.5)
            blob.endPoint = CGPoint(x: 1, y: 1)
            layer.addSublayer(blob)
        }
        apply(.fallback, animated: false)
        registerForTraitChanges([UITraitAccessibilityContrast.self]) { (view: AmbientBackgroundView, _) in
            view.apply(view.palette, animated: false)
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(accessibilityChanged),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func accessibilityChanged() {
        apply(palette, animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        base.frame = bounds
        let side = max(bounds.width, bounds.height) * 1.1
        let centers = [
            CGPoint(x: bounds.width * 0.15, y: bounds.height * 0.1),
            CGPoint(x: bounds.width * 0.95, y: bounds.height * 0.45),
            CGPoint(x: bounds.width * 0.25, y: bounds.height * 0.95),
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (blob, center) in zip(blobs, centers) {
            blob.frame = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        }
        CATransaction.commit()
    }

    func apply(_ palette: CoverPalette, animated: Bool = true) {
        self.palette = palette
        let flat = UIAccessibility.isReduceTransparencyEnabled
        let duration = animated && !UIAccessibility.isReduceMotionEnabled ? 0.6 : 0

        // Never near-black: the darkest field still carries the cover's hue, deep enough
        // for white text at 4.5:1.
        let fields = palette.colors.map { $0.clampedBrightness(min: 0.24, max: 0.46) }
        UIView.animate(withDuration: duration) {
            self.base.backgroundColor = fields.last?.clampedBrightness(min: 0.2, max: 0.3)
        }
        for (index, blob) in blobs.enumerated() {
            let color = fields[index % fields.count]
            let colors = flat ? [UIColor.clear.cgColor, UIColor.clear.cgColor] : [
                color.withAlphaComponent(1).cgColor,
                color.withAlphaComponent(0).cgColor,
            ]
            if duration > 0 {
                let fade = CABasicAnimation(keyPath: "colors")
                fade.fromValue = blob.presentation()?.colors ?? blob.colors
                fade.toValue = colors
                fade.duration = duration
                blob.add(fade, forKey: "colors")
            }
            blob.colors = colors
        }
    }
}

/// The faint cover-tinted wash at the top of list screens (≤ 15% opacity), fading as you scroll.
final class TopGlowView: UIView {
    private let gradient = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(gradient)
        // Hidden until a screen has a cover to take the colour from (spec §0).
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, 320))
    }

    func setColor(_ color: UIColor) {
        let resolved = color.resolvedColor(with: traitCollection)
        gradient.colors = [resolved.withAlphaComponent(0.15).cgColor, resolved.withAlphaComponent(0).cgColor]
        isHidden = false
    }

    /// Tints the glow with the main colour of the cover at `url`; no cover, no glow.
    func follow(_ url: URL?) {
        guard url != followedURL else { return }
        followedURL = url
        guard let url else {
            isHidden = true
            return
        }
        Task { [weak self] in
            guard let image = await ArtworkProvider.image(for: url) else { return }
            let palette = await CoverPalette.extract(from: image)
            guard let self, followedURL == url, let color = palette.colors.first else { return }
            setColor(color.adjusted(brightnessCap: 0.9, saturationScale: 1.2))
        }
    }

    private var followedURL: URL?

    /// Call from `scrollViewDidScroll`; the glow is gone after ~200pt of scrolling.
    func track(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        alpha = max(0, 1 - offset / 200)
    }
}
#endif
