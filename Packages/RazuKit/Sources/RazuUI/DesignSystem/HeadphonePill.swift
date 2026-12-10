#if os(iOS)
import RazuPlayback
import UIKit

/// The "headphones connected" capsule (spec §6): drops in 8pt below the safe area,
/// shows the device, EQ state and connection, then leaves after about two seconds.
final class HeadphonePill: UIView {
    struct Content {
        var deviceName: String
        var connection: String
        var eqStatus: String
        var symbol: String
    }

    private init(_ content: Content) {
        super.init(frame: .zero)
        let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        material.layer.cornerCurve = .continuous
        material.clipsToBounds = true
        addSubview(material)
        material.pinEdges(to: self)
        self.material = material

        let icon = UIImageView(image: UIImage(systemName: content.symbol))
        icon.preferredSymbolConfiguration = .init(pointSize: 22, weight: .medium)
        icon.tintColor = .label
        let title = UILabel()
        title.text = content.deviceName
        title.font = .preferred(.subheadline, weight: .semibold)
        let detail = UILabel()
        detail.text = "\(content.connection) · \(content.eqStatus)"
        detail.font = .preferredFont(forTextStyle: .caption1)
        detail.textColor = .secondaryLabel
        for label in [title, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.maximumContentSizeCategory = .accessibilityMedium
        }
        let labels = UIStackView(arrangedSubviews: [title, detail])
        labels.axis = .vertical
        let row = UIStackView(arrangedSubviews: [icon, labels])
        row.spacing = Theme.Spacing.medium
        row.alignment = .center
        material.contentView.addSubview(row)
        row.pinEdges(to: material.contentView, insets: .init(top: 10, leading: 16, bottom: 10, trailing: 22))
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 6)
        isAccessibilityElement = true
        accessibilityLabel = "\(content.deviceName)已连接，\(content.eqStatus)"
    }

    private var material: UIVisualEffectView?

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        material?.layer.cornerRadius = bounds.height / 2
    }

    private weak static var current: HeadphonePill?

    /// Shows the pill over everything in `window`, replacing one already on screen.
    static func show(_ content: Content, in window: UIWindow) {
        current?.removeFromSuperview()
        let pill = HeadphonePill(content)
        current = pill
        pill.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(pill)
        NSLayoutConstraint.activate([
            pill.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            pill.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 8),
            pill.widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor, constant: -40),
        ])
        window.layoutIfNeeded()
        pill.alpha = 0
        pill.transform = CGAffineTransform(translationX: 0, y: -24).scaledBy(x: 0.92, y: 0.92)
        Theme.animate {
            pill.alpha = 1
            pill.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: pill.accessibilityLabel)
        Task { @MainActor [weak pill] in
            try? await Task.sleep(for: .seconds(2.2))
            guard let pill else { return }
            Theme.animate {
                pill.alpha = 0
                pill.transform = CGAffineTransform(translationX: 0, y: -16)
            } completion: {
                pill.removeFromSuperview()
            }
        }
    }
}

extension AudioSessionController.Output {
    var connectionName: String {
        switch kind {
        case .wired: "有线"
        case .bluetooth: "蓝牙"
        case .usb: "USB"
        case .airPlay: "AirPlay"
        case .carPlay: "CarPlay"
        case .speaker, .other: "扬声器"
        }
    }

    var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("airpods max") {
            return "airpodsmax"
        }
        if lower.contains("airpods pro") {
            return "airpodspro"
        }
        if lower.contains("airpods") {
            return "airpods"
        }
        if lower.contains("beats") {
            return "beats.headphones"
        }
        return "headphones"
    }

    /// AirPods and Beats show the system's own card first; wait it out.
    var presentationDelay: Duration {
        let lower = name.lowercased()
        return lower.contains("airpods") || lower.contains("beats") ? .milliseconds(1500) : .zero
    }
}
#endif
