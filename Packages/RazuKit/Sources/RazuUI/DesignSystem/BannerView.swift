#if os(iOS)
import RazuCore
import UIKit

/// "What happened + one action", shown under the navigation bar.
final class BannerView: UIView {
    struct Content {
        var message: String
        var actionTitle: String?
        var action: (() -> Void)?
    }

    init(_ content: Content, onDismiss: @escaping (BannerView) -> Void) {
        super.init(frame: .zero)
        let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        material.roundCorners(Theme.Radius.card)
        addSubview(material)
        material.pinEdges(to: self)

        let label = UILabel()
        label.text = content.message
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0

        var views: [UIView] = [label]
        if let title = content.actionTitle {
            var configuration = UIButton.Configuration.plain()
            configuration.title = title
            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                content.action?()
                if let self {
                    onDismiss(self)
                }
            })
            button.setContentHuggingPriority(.required, for: .horizontal)
            views.append(button)
        }
        let stack = UIStackView(arrangedSubviews: views)
        stack.alignment = .center
        stack.spacing = Theme.Spacing.small
        material.contentView.addSubview(stack)
        stack.pinEdges(to: material.contentView, insets: .init(top: 10, leading: 16, bottom: 10, trailing: 8))

        isAccessibilityElement = false
        UIAccessibility.post(notification: .announcement, argument: content.message)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

extension UIViewController {
    /// Shows a banner below the top safe area until its action is used or it times out.
    func showBanner(_ content: BannerView.Content, duration: TimeInterval = 6) {
        view.subviews.compactMap { $0 as? BannerView }.forEach { $0.removeFromSuperview() }
        let banner = BannerView(content) { $0.removeFromSuperview() }
        banner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.small),
            banner.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
        banner.alpha = 0
        banner.transform = CGAffineTransform(translationX: 0, y: -12)
        Theme.animate {
            banner.alpha = 1
            banner.transform = .identity
        }
        Task { [weak banner] in
            try? await Task.sleep(for: .seconds(duration))
            guard let banner else { return }
            Theme.animate {
                banner.alpha = 0
            } completion: {
                banner.removeFromSuperview()
            }
        }
    }

    func presentError(_ error: any Error) {
        showBanner(.init(message: ErrorMessage.describe(error)))
    }
}

/// Human wording for errors shown to the user.
enum ErrorMessage {
    static func describe(_ error: any Error) -> String {
        switch error as? SourceError {
        case .notSignedIn: "登录已过期，请重新登录"
        case .notFound: "找不到这首歌"
        case .restricted: "没有版权或需要会员"
        case .unsupported: "这个来源不支持这项操作"
        case let .server(code, message): "服务器出错（\(code)）\(message.map { "：\($0.prefix(80))" } ?? "")"
        case nil: (error as NSError).localizedDescription
        }
    }
}
#endif
