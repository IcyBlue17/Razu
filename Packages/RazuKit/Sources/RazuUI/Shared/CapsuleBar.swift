#if os(iOS)
import UIKit

/// A scrolling row of capsule buttons where one is selected: library categories,
/// search scopes (spec §2, §15).
final class CapsuleBar: UICollectionReusableView {
    private let stack = UIStackView()
    private let scroll = UIScrollView()
    private var onSelect: ((Int) -> Void)?
    private var selected = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.clipsToBounds = false
        addSubview(scroll)
        scroll.pinEdges(to: self)
        stack.spacing = Theme.Spacing.small
        scroll.addSubview(stack)
        // Edge to edge; the side margin is a content inset, so capsules scroll under the edge.
        stack.pinEdges(to: scroll.contentLayoutGuide, insets: .init(top: 6, leading: 0, bottom: 12, trailing: 0))
        stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -18).isActive = true
        preservesSuperviewLayoutMargins = true
        accessibilityTraits = .tabBar
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutMarginsDidChange() {
        super.layoutMarginsDidChange()
        let side = directionalLayoutMargins.leading
        scroll.contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: directionalLayoutMargins.trailing)
        if scroll.contentOffset.x <= 0 { scroll.contentOffset.x = -side }
    }

    func configure(titles: [String], selected: Int, onSelect: @escaping (Int) -> Void) {
        self.onSelect = onSelect
        if stack.arrangedSubviews.count != titles.count {
            for view in stack.arrangedSubviews {
                view.removeFromSuperview()
            }
            for index in titles.indices {
                let button = UIButton(primaryAction: UIAction { [weak self] _ in
                    self?.select(index)
                    self?.onSelect?(index)
                })
                stack.addArrangedSubview(button)
            }
        }
        for (button, title) in zip(stack.arrangedSubviews.compactMap { $0 as? UIButton }, titles) {
            button.configuration = Self.configuration(title: title, isSelected: false)
        }
        select(selected)
    }

    private func select(_ index: Int) {
        selected = index
        for (offset, button) in stack.arrangedSubviews.compactMap({ $0 as? UIButton }).enumerated() {
            let isSelected = offset == index
            button.configuration = Self.configuration(title: button.configuration?.title, isSelected: isSelected)
            button.accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    private static func configuration(title: String?, isSelected: Bool) -> UIButton.Configuration {
        var configuration: UIButton.Configuration = isSelected ? .filled() : .gray()
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .medium
        configuration.title = title
        configuration.contentInsets = .init(top: 6, leading: 14, bottom: 6, trailing: 14)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferred(.subheadline, weight: isSelected ? .semibold : .regular)
            return attributes
        }
        return configuration
    }
}
#endif
