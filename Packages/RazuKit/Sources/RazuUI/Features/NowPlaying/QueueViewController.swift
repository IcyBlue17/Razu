#if os(iOS)
import RazuCore
import RazuPlayback
import UIKit

/// "Up next": drag to reorder, long-press to remove, tap to jump. Shuffle and repeat on top.
final class QueueViewController: UITableViewController {
    private let player: PlayerController
    private var upcoming: [QueueItem] = []

    init(player: PlayerController) {
        self.player = player
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.12)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "item")
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
        tableView.tableHeaderView = makeHeader()
        reload()
    }

    /// Reads the queue; called by the container whenever the player changes.
    func reload() {
        let latest = Array(player.queue.upcoming)
        guard latest.map(\.id) != upcoming.map(\.id) else { return }
        upcoming = latest
        guard isViewLoaded else { return }
        tableView.reloadData()
        updateHeader()
    }

    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)
    private let originLabel = UILabel()

    private func makeHeader() -> UIView {
        originLabel.font = .preferred(.headline, weight: .semibold)
        originLabel.textColor = .white
        originLabel.adjustsFontForContentSizeCategory = true
        shuffleButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            player.setShuffled(!player.queue.isShuffled)
            upcoming = []
            reload()
        }, for: .primaryActionTriggered)
        repeatButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let modes = PlaybackQueue.RepeatMode.allCases
            let index = modes.firstIndex(of: player.queue.repeatMode) ?? 0
            player.setRepeatMode(modes[(index + 1) % modes.count])
            updateHeader()
        }, for: .primaryActionTriggered)
        let row = UIStackView(arrangedSubviews: [originLabel, shuffleButton, repeatButton])
        row.spacing = Theme.Spacing.small
        row.alignment = .center
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 56))
        header.addSubview(row)
        row.pinEdges(to: header, insets: .init(top: 8, leading: 20, bottom: 8, trailing: 16))
        updateHeader()
        return header
    }

    private func updateHeader() {
        originLabel.text = player.origin.map { "接下来 · \($0.title)" } ?? "接下来"
        shuffleButton.configuration = Self.toggle(symbol: "shuffle", isOn: player.queue.isShuffled)
        shuffleButton.accessibilityLabel = player.queue.isShuffled ? "随机播放：开" : "随机播放：关"
        let mode = player.queue.repeatMode
        repeatButton.configuration = Self.toggle(symbol: mode == .one ? "repeat.1" : "repeat", isOn: mode != .off)
        repeatButton.accessibilityLabel = switch mode {
        case .off: "重复：关"
        case .all: "重复：全部"
        case .one: "重复：单曲"
        }
    }

    private static func toggle(symbol: String, isOn: Bool) -> UIButton.Configuration {
        var configuration: UIButton.Configuration = isOn ? .filled() : .plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = isOn ? .black : UIColor.white.withAlphaComponent(0.7)
        configuration.baseBackgroundColor = UIColor.white.withAlphaComponent(0.85)
        return configuration
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        upcoming.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "item", for: indexPath)
        let item = upcoming[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.track.title
        content.secondaryText = item.track.artist
        content.textProperties.color = .white
        content.secondaryTextProperties.color = UIColor.white.withAlphaComponent(0.6)
        let url = item.candidates.lazy.compactMap(\.artworkURL).first
        content.image = ArtworkProvider.cachedImage(for: url) ?? UIImage(systemName: "music.note")
        content.imageProperties.maximumSize = CGSize(width: 40, height: 40)
        content.imageProperties.reservedLayoutSize = CGSize(width: 40, height: 40)
        content.imageProperties.cornerRadius = Theme.Radius.thumbnail
        content.imageProperties.tintColor = UIColor.white.withAlphaComponent(0.4)
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        cell.showsReorderControl = true
        return cell
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        false
    }

    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        let item = upcoming.remove(at: from.row)
        upcoming.insert(item, at: to.row)
        player.moveUpcoming(item.id, to: to.row)
    }

    /// Rows stay in reorder mode, so removal lives in the long-press menu.
    override func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        let item = upcoming[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "下一首播放", image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward")) { _ in
                    self?.player.moveUpcoming(item.id, to: 0)
                    self?.upcoming = []
                    self?.reload()
                },
                UIAction(title: "从队列移除", image: UIImage(systemName: "minus.circle"), attributes: .destructive) { _ in
                    self?.player.remove(item.id)
                    self?.reload()
                },
            ])
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        player.jump(to: upcoming[indexPath.row].id)
    }
}
#endif
