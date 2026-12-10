#if os(iOS)
import UIKit

/// Shared metrics and motion, so every screen feels like one app.
///
/// Spacing and radii follow system defaults; motion is a single soft system spring.
@MainActor
enum Theme {
    enum Spacing {
        static let tight: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let standard: CGFloat = 16
        static let large: CGFloat = 20
        static let section: CGFloat = 28
    }

    enum Radius {
        static let thumbnail: CGFloat = 6
        static let card: CGFloat = 14
        static let shelfArtwork: CGFloat = 12
        static let miniArtwork: CGFloat = 8
    }

    enum Size {
        static let shelfArtwork: CGFloat = 148
        static let rowArtwork: CGFloat = 44
    }

    /// The app's one spring: ~0.45s, damping 0.86. No bounce theatrics.
    static func spring(duration: TimeInterval = 0.45) -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(duration: duration, timingParameters: UISpringTimingParameters(dampingRatio: 0.86))
    }

    static func animate(_ animations: @escaping () -> Void, completion: (() -> Void)? = nil) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: 0.2, animations: animations) { _ in completion?() }
            return
        }
        let animator = spring()
        animator.addAnimations(animations)
        animator.addCompletion { _ in completion?() }
        animator.startAnimation()
    }
}

extension UIView {
    /// Continuous ("squircle") rounded corners, the system look.
    func roundCorners(_ radius: CGFloat) {
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        clipsToBounds = true
    }

    /// Pins all four edges to `other` (or its layout guide) with optional insets.
    func pinEdges(to guide: any LayoutAnchorProviding, insets: NSDirectionalEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: guide.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: insets.leading),
            bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -insets.bottom),
            trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -insets.trailing),
        ])
    }
}

/// Anything with edge anchors: views and layout guides.
@MainActor
protocol LayoutAnchorProviding {
    var topAnchor: NSLayoutYAxisAnchor { get }
    var bottomAnchor: NSLayoutYAxisAnchor { get }
    var leadingAnchor: NSLayoutXAxisAnchor { get }
    var trailingAnchor: NSLayoutXAxisAnchor { get }
}

extension UIView: LayoutAnchorProviding {}
extension UILayoutGuide: LayoutAnchorProviding {}

extension UIFont {
    /// A Dynamic Type style with a heavier weight, scaled with the user's text size.
    static func preferred(_ style: TextStyle, weight: Weight) -> UIFont {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
        let font = UIFont.systemFont(ofSize: descriptor.pointSize, weight: weight)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
    }
}
#endif
