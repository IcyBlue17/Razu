#if os(iOS)
import RazuCore
import UIKit

/// "歌曲信息": the song's details and every version Razu knows about.
final class TrackInfoViewController: UITableViewController {
    private let row: TrackRow
    private let sources: [Source]

    init(row: TrackRow, sources: [Source]) {
        self.row = row
        self.sources = sources
        super.init(style: .insetGrouped)
        title = "歌曲信息"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private var details: [(String, String)] {
        [
            ("标题", row.track.title),
            ("艺人", row.track.artist),
            ("专辑", row.track.album ?? "—"),
            ("时长", row.track.duration?.clockText ?? "—"),
            ("ISRC", row.track.isrc ?? "—"),
        ]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : "版本"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? details.count : row.variants.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        if indexPath.section == 0 {
            var content = UIListContentConfiguration.valueCell()
            content.text = details[indexPath.row].0
            content.secondaryText = details[indexPath.row].1
            cell.contentConfiguration = content
        } else {
            let variant = row.variants[indexPath.row]
            var content = UIListContentConfiguration.subtitleCell()
            content.text = sources.first { $0.id == variant.sourceID }?.displayName ?? "未知来源"
            content.secondaryText = [
                variant.format,
                variant.quality?.label,
                variant.duration?.clockText,
                variant.availability.canPlay ? nil : "无法播放",
                variant.matchConfidence < 1 ? "自动匹配 \(Int(variant.matchConfidence * 100))%" : nil,
            ].compactMap(\.self).joined(separator: " · ")
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
        }
        return cell
    }
}
#endif
