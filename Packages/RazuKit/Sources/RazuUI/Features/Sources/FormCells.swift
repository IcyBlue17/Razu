#if os(iOS)
import UIKit

/// A grouped-table row holding a single text field.
final class TextFieldCell: UITableViewCell {
    let field = UITextField()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        contentView.addSubview(field)
        field.pinEdges(to: contentView.layoutMarginsGuide)
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

extension UITableViewCell {
    /// A plain value row: title on the left, value on the right.
    static func value(_ title: String, _ value: String?, symbol: String? = nil, tint: UIColor? = nil) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.valueCell()
        content.text = title
        content.secondaryText = value
        if let symbol {
            content.image = UIImage(systemName: symbol)
            content.imageProperties.tintColor = tint
        }
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        return cell
    }

    /// A tappable row that reads like a button.
    static func action(_ title: String, symbol: String? = nil, enabled: Bool = true, destructive: Bool = false) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.cell()
        content.text = title
        content.textProperties.color = !enabled ? .tertiaryLabel : destructive ? .systemRed : .tintColor
        if let symbol {
            content.image = UIImage(systemName: symbol)
            content.imageProperties.tintColor = content.textProperties.color
        }
        cell.contentConfiguration = content
        cell.selectionStyle = enabled ? .default : .none
        cell.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        return cell
    }

    /// A row with a switch bound to `isOn`.
    static func toggle(_ title: String, subtitle: String? = nil, isOn: Bool, onChange: @escaping (Bool) -> Void) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.secondaryText = subtitle
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        let toggle = UISwitch(frame: .zero, primaryAction: UIAction { action in
            guard let toggle = action.sender as? UISwitch else { return }
            onChange(toggle.isOn)
        })
        toggle.isOn = isOn
        cell.accessoryView = toggle
        return cell
    }
}
#endif
