#if os(iOS)
import UIKit

/// A scrolling row of capsule buttons where one is selected: library categories,
/// search scopes (spec §2, §15).
final class CapsuleBar: UICollectionReusableView {
    private let stack = UIStackView()
    private var onSelect: ((Int) -> Void)?
    private var selected = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        addSubview(scroll)
        scroll.pinEdges(to: self)
        stack.spacing = Theme.Spacing.small
        scroll.addSubview(stack)
        stack.pinEdges(to: scroll.contentLayoutGuide, insets: .init(top: 8, leading: 16, bottom: 12, trailing: 16))
        stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, constant: -20).isActive = true
        accessibilityTraits = .tabBar
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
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
        return configuration
    }
}
#endif
