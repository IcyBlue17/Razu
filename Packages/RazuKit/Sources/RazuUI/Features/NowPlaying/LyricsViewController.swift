#if os(iOS)
import RazuCore
import UIKit

/// Big line-by-line lyrics: the current line is full white, others dimmed, no blur (spec §3).
/// Tapping a line seeks to it. Manual scrolling pauses auto-scroll for a few seconds.
final class LyricsViewController: UITableViewController {
    enum Content: Equatable {
        case loading
        case lyrics(Lyrics)
        case missing
    }

    var onSeek: ((TimeInterval) -> Void)?
    private var content = Content.loading
    private var currentLine: Int?
    private var lastManualScroll = Date.distantPast
    var isLarge = false {
        didSet { tableView.reloadData() }
    }

    init() {
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "line")
        tableView.contentInset = .init(top: 24, left: 0, bottom: 240, right: 0)
    }

    func show(_ content: Content) {
        guard content != self.content else { return }
        self.content = content
        currentLine = nil
        tableView.reloadData()
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
        switch content {
        case .loading:
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        case .missing:
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.text = "这首歌没有歌词"
            configuration.textProperties.color = UIColor.white.withAlphaComponent(0.6)
            contentUnavailableConfiguration = configuration
        case .lyrics:
            contentUnavailableConfiguration = nil
        }
    }

    /// Call often (a few times a second) with the playback position.
    func update(time: TimeInterval) {
        guard case let .lyrics(lyrics) = content, let index = lyrics.lineIndex(at: time), index != currentLine else { return }
        let previous = currentLine
        currentLine = index
        let rows = [previous, index].compactMap { $0 }.map { IndexPath(row: $0, section: 0) }
        UIView.performWithoutAnimation { tableView.reloadRows(at: rows, with: .none) }
        guard Date.now.timeIntervalSince(lastManualScroll) > 3 else { return }
        Theme.animate { [tableView] in
            tableView?.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: false)
        }
    }

    override func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        lastManualScroll = .now
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if case let .lyrics(lyrics) = content { return lyrics.lines.count }
        return 0
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "line", for: indexPath)
        guard case let .lyrics(lyrics) = content else { return cell }
        let line = lyrics.lines[indexPath.row]
        let isCurrent = indexPath.row == currentLine || lyrics.timing == .unsynced
        var configuration = UIListContentConfiguration.subtitleCell()
        configuration.text = line.text
        configuration.secondaryText = line.translation
        configuration.textProperties.font = .preferred(isLarge ? .title1 : .title2, weight: .bold)
        configuration.textProperties.color = UIColor.white.withAlphaComponent(isCurrent ? 1 : 0.35)
        configuration.secondaryTextProperties.font = .preferred(.body, weight: .semibold)
        configuration.secondaryTextProperties.color = UIColor.white.withAlphaComponent(isCurrent ? 0.75 : 0.25)
        configuration.textToSecondaryTextVerticalPadding = 4
        configuration.directionalLayoutMargins = .init(top: 10, leading: 24, bottom: 10, trailing: 24)
        configuration.textProperties.alignment = line.isSecondaryVoice ? .trailing : .natural
        configuration.secondaryTextProperties.alignment = configuration.textProperties.alignment
        cell.contentConfiguration = configuration
        cell.backgroundColor = .clear
        cell.selectionStyle = .none
        cell.accessibilityTraits = isCurrent ? [.staticText, .updatesFrequently] : .staticText
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard case let .lyrics(lyrics) = content, lyrics.timing != .unsynced else { return }
        onSeek?(lyrics.lines[indexPath.row].start)
        lastManualScroll = .distantPast
    }

    /// The current line and the one after, for the cover-mode preview.
    func preview(at time: TimeInterval) -> (current: String?, next: String?) {
        guard case let .lyrics(lyrics) = content, let index = lyrics.lineIndex(at: time) else { return (nil, nil) }
        let next = lyrics.lines.indices.contains(index + 1) ? lyrics.lines[index + 1].text : nil
        return (lyrics.lines[index].text, next)
    }
}
#endif
