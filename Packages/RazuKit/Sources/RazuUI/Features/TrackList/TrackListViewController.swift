#if os(iOS)
import RazuCore
import RazuLibrary
import RazuPlayback
import UIKit

/// A list of songs: a playlist, an album, an artist, or the whole library.
///
/// Rows don't show their source (spec §4); long-press or "⋯" opens the song menu with
/// "播放来源". Songs with no playable version are greyed out.
final class TrackListViewController: UICollectionViewController {
    enum Content {
        case playlist(Playlist)
        case album(title: String, artist: String)
        case artist(String)
        case allSongs
        case liked
        /// Songs fetched on demand, e.g. a recommended playlist on a source.
        case remote(title: String, load: @MainActor () async throws -> [TrackRow])
    }

    private let content: Content
    private let context: AppContext
    private var rows: [TrackRow] = []
    private var sources: [Source] = []
    private var ownPlaylists: [Playlist] = []
    private var playlist: Playlist?
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private var observation: Task<Void, Never>?
    private let glow = TopGlowView()
    private var loadingArtwork: Set<URL> = []

    init(content: Content, context: AppContext) {
        self.content = content
        self.context = context
        if case let .playlist(playlist) = content {
            self.playlist = playlist
        }
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.headerMode = .supplementary
        let swipe = SwipeProvider()
        configuration.trailingSwipeActionsConfigurationProvider = { indexPath in swipe.handler?(indexPath) }
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration))
        swipe.handler = { [weak self] indexPath in self?.swipeActions(at: indexPath) }
        title = Self.title(for: content)
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func title(for content: Content) -> String {
        switch content {
        case let .playlist(playlist): playlist.name
        case let .album(title, _): title
        case let .artist(name): name
        case .allSongs: "歌曲"
        case .liked: "喜欢的音乐"
        case let .remote(title, _): title
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .systemBackground
        collectionView.backgroundView = glow
        configureDataSource()
        startObserving()
        navigationTitle.text = title
        navigationTitle.font = .preferred(.headline, weight: .semibold)
        navigationTitle.alpha = 0
        navigationItem.titleView = navigationTitle
        updateMoreMenu()
    }

    /// The bar title stays hidden until the header's own title scrolls away.
    private let navigationTitle = UILabel()

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        glow.track(scrollView)
        let header = collectionView.layoutAttributesForSupplementaryElement(
            ofKind: UICollectionView.elementKindSectionHeader,
            at: IndexPath(item: 0, section: 0)
        )
        // Roughly where the header's title sits: below the 220pt cover.
        let threshold = (header?.frame.minY ?? 0) + 250
        let visible = scrollView.contentOffset.y + scrollView.adjustedContentInset.top > threshold
        guard visible != (navigationTitle.alpha > 0) else { return }
        UIView.animate(withDuration: 0.2) { self.navigationTitle.alpha = visible ? 1 : 0 }
    }

    // MARK: More menu

    private func updateMoreMenu() {
        var actions: [UIMenuElement] = [
            UIAction(title: "下载", image: UIImage(systemName: "arrow.down.circle")) { [weak self] _ in
                self?.showBanner(.init(message: "下载功能即将加入"))
            },
            UIAction(title: "分享", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                self?.share()
            },
        ]
        if let playlist {
            actions.append(contentsOf: playlistActions(playlist))
        }
        let button = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: actions))
        button.accessibilityLabel = "更多"
        navigationItem.rightBarButtonItem = button
    }

    private func playlistActions(_ playlist: Playlist) -> [UIMenuElement] {
        let store = context.store
        var actions: [UIMenuElement] = []
        if playlist.kind == .razu {
            actions.append(UIAction(title: "重命名", image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.rename(playlist)
            })
        } else if playlist.syncMode != .none {
            actions.append(UIAction(title: "断开同步，改为 Razu 歌单", image: UIImage(systemName: "link")) { _ in
                Task { try? await store.detachPlaylist(playlist.id) }
            })
        }
        if playlist.kind == .razu {
            let delete = UIAction(title: "删除歌单", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                Task {
                    try? await store.deletePlaylist(playlist.id)
                    self?.navigationController?.popViewController(animated: true)
                }
            }
            actions.append(UIMenu(options: .displayInline, children: [delete]))
        }
        return actions
    }

    private func rename(_ playlist: Playlist) {
        let alert = UIAlertController(title: "重命名歌单", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = playlist.name }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        let store = context.store
        alert.addAction(UIAlertAction(title: "好", style: .default) { [weak self, weak alert] _ in
            guard let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
            Task { try? await store.renamePlaylist(playlist.id, to: name) }
            self?.title = name
            self?.navigationTitle.text = name
        })
        present(alert, animated: true)
    }

    private func share() {
        let text = ([title ?? ""] + rows.prefix(30).map { "\($0.track.title) - \($0.track.artist)" }).joined(separator: "\n")
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(sheet, animated: true)
    }

    // MARK: Data

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let self, let row = rows.first(where: { $0.id == id }) else { return }
            configure(cell, with: row)
        }
        let header = UICollectionView.SupplementaryRegistration<TrackListHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, _ in
            guard let self else { return }
            header.configure(
                title: title ?? "",
                subtitle: subtitle,
                artworkURL: playlist?.artworkURL ?? rows.first?.artworkURL,
                onPlay: { [weak self] in self?.play(shuffled: false) },
                onShuffle: { [weak self] in self?.play(shuffled: true) }
            )
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    private var subtitle: String {
        var parts = ["\(rows.count) 首"]
        if let playlist, playlist.kind == .mirrored, let origin = playlist.originSourceID,
           let source = sources.first(where: { $0.id == origin }) {
            parts.append("来自\(source.displayName)")
        }
        let total = rows.compactMap(\.track.duration).reduce(0, +)
        if total > 0 {
            parts.append("\(Int(total / 60)) 分钟")
        }
        return parts.joined(separator: " · ")
    }

    /// Loads rows and keeps them current. Holds `self` weakly so popping the screen ends it.
    private func startObserving() {
        let store = context.store
        let content = content
        let context = context
        observation = Task { [weak self] in
            let sources = await context.sources()
            let own = await ((try? store.playlists()) ?? []).filter { $0.kind == .razu }
            self?.sources = sources
            self?.ownPlaylists = own

            do {
                switch content {
                case let .playlist(playlist):
                    for try await items in store.observeItems(in: playlist.id) {
                        let latest = try? await store.playlist(playlist.id)
                        guard let self else { return }
                        self.playlist = latest ?? playlist
                        apply(items.map(TrackRow.init))
                    }
                case let .album(title, artist):
                    let tracks = try await store.tracks(album: title, artist: artist)
                    self?.apply(tracks.map(TrackRow.init))
                case let .artist(name):
                    let tracks = try await store.tracks(artist: name)
                    self?.apply(tracks.map(TrackRow.init))
                case .allSongs:
                    for try await tracks in store.observeTracks(order: .title) {
                        guard let self else { return }
                        apply(tracks.map(TrackRow.init))
                    }
                case .liked:
                    for try await tracks in store.observeTracks() {
                        guard let self else { return }
                        apply(tracks.filter(\.track.isLiked).map(TrackRow.init))
                    }
                case let .remote(_, load):
                    self?.contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
                    let rows = try await load()
                    self?.apply(rows)
                }
            } catch {
                self?.presentError(error)
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || isBeingDismissed {
            observation?.cancel()
        }
    }

    private func apply(_ rows: [TrackRow]) {
        self.rows = rows
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(rows.map(\.id))
        let existing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(rows.map(\.id).filter(existing.contains))
        snapshot.reloadSections([0])
        dataSource.apply(snapshot, animatingDifferences: !existing.isEmpty)
        glow.follow(playlist?.artworkURL ?? rows.first?.artworkURL)
        updateEmptyState()
    }

    private func updateEmptyState() {
        guard rows.isEmpty else {
            contentUnavailableConfiguration = nil
            return
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "music.note")
        switch content {
        case .playlist:
            configuration.text = "歌单里还没有歌"
            configuration.secondaryText = "长按任何一首歌，选「添加到歌单」"
        case .liked:
            configuration.text = "还没有喜欢的歌"
        default:
            configuration.text = "这里还没有歌"
            configuration.secondaryText = "连接一个音乐来源后再来看看"
        }
        contentUnavailableConfiguration = configuration
    }

    // MARK: Cells

    private func isPlayable(_ row: TrackRow) -> Bool {
        !row.candidates(sources: sources, policy: playlist?.sourcePolicy, quality: context.preferences.streamingQuality).isEmpty
    }

    private func configure(_ cell: UICollectionViewListCell, with row: TrackRow) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = row.track.title
        content.secondaryText = row.track.artist
        content.textProperties.numberOfLines = 1
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = ArtworkProvider.cachedImage(for: row.artworkURL) ?? Self.placeholder
        content.imageProperties.maximumSize = CGSize(width: Theme.Size.rowArtwork, height: Theme.Size.rowArtwork)
        content.imageProperties.reservedLayoutSize = CGSize(width: Theme.Size.rowArtwork, height: Theme.Size.rowArtwork)
        content.imageProperties.cornerRadius = Theme.Radius.thumbnail

        let playable = isPlayable(row)
        if !playable {
            content.textProperties.color = .secondaryLabel
            content.secondaryTextProperties.color = .tertiaryLabel
        }
        cell.contentConfiguration = content
        cell.accessibilityHint = playable ? nil : "无法播放"

        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        more.tintColor = .secondaryLabel
        more.showsMenuAsPrimaryAction = true
        more.menu = menu(for: row)
        more.accessibilityLabel = "更多"
        cell.accessories = [.customView(configuration: .init(customView: more, placement: .trailing(), reservedLayoutWidth: .actual))]

        loadArtworkIfNeeded(row)
    }

    private static let placeholder = UIImage(systemName: "music.note")?
        .withConfiguration(UIImage.SymbolConfiguration(pointSize: 16))
        .withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)

    private func loadArtworkIfNeeded(_ row: TrackRow) {
        guard let url = row.artworkURL, ArtworkProvider.cachedImage(for: url) == nil, !loadingArtwork.contains(url) else { return }
        loadingArtwork.insert(url)
        Task { [weak self] in
            _ = await ArtworkProvider.image(for: url)
            guard let self else { return }
            var snapshot = dataSource.snapshot()
            let visible = Set(snapshot.itemIdentifiers)
            let ids = rows.filter { $0.artworkURL == url }.map(\.id).filter(visible.contains)
            snapshot.reconfigureItems(ids)
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    private func menu(for row: TrackRow) -> UIMenu {
        var menu = TrackMenu(
            row: row,
            context: context,
            sources: sources,
            playlist: playlist,
            ownPlaylists: ownPlaylists,
            presenter: self
        )
        menu.showAlbum = { [weak self] track in
            guard let self, let album = track.album else { return }
            navigationController?.pushViewController(
                TrackListViewController(content: .album(title: album, artist: track.artist), context: context),
                animated: true
            )
        }
        menu.showArtist = { [weak self] track in
            guard let self else { return }
            navigationController?.pushViewController(
                TrackListViewController(content: .artist(track.artist), context: context),
                animated: true
            )
        }
        return menu.make()
    }

    // MARK: Interaction

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard rows.indices.contains(indexPath.item) else { return }
        guard isPlayable(rows[indexPath.item]) else {
            showBanner(.init(message: "这首歌在所有来源都无法播放"))
            return
        }
        play(startingAt: indexPath.item)
    }

    private func play(startingAt index: Int = 0, shuffled: Bool = false) {
        let quality = context.preferences.streamingQuality
        let items = rows.map { $0.queueItem(sources: sources, policy: playlist?.sourcePolicy, quality: quality) }
        guard !items.isEmpty else { return }
        let origin = QueueOrigin(title: title ?? "", playlistID: playlist?.id)
        context.player.play(items, startingAt: shuffled ? Int.random(in: items.indices) : index, from: origin)
        if shuffled {
            context.player.setShuffled(true)
        }
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, rows.indices.contains(indexPath.item) else { return nil }
        let row = rows[indexPath.item]
        return UIContextMenuConfiguration(identifier: row.id as NSString, previewProvider: nil) { [weak self] _ in
            self?.menu(for: row)
        }
    }

    private func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard rows.indices.contains(indexPath.item), let entry = rows[indexPath.item].entry,
              playlist?.kind == .razu || playlist?.syncMode == .twoWay
        else { return nil }
        let store = context.store
        let remove = UIContextualAction(style: .destructive, title: "移除") { _, _, done in
            Task {
                try? await store.removeEntries([entry.id])
                done(true)
            }
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
}

/// Lets the layout ask for swipe actions before `self` exists.
private final class SwipeProvider {
    var handler: ((IndexPath) -> UISwipeActionsConfiguration?)?
}

/// Cover, title, details and the two big buttons at the top of a song list.
final class TrackListHeaderView: UICollectionReusableView {
    private let artwork = ArtworkView(cornerRadius: Theme.Radius.card)
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var onPlay: (() -> Void)?
    private var onShuffle: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = .preferred(.title2, weight: .bold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center

        let play = Self.button(title: "播放", symbol: "play.fill", prominent: true) { [weak self] in self?.onPlay?() }
        let shuffle = Self.button(title: "随机播放", symbol: "shuffle", prominent: false) { [weak self] in self?.onShuffle?() }
        let buttons = UIStackView(arrangedSubviews: [play, shuffle])
        buttons.spacing = Theme.Spacing.medium
        buttons.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [artwork, titleLabel, subtitleLabel, buttons])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.small
        stack.setCustomSpacing(Theme.Spacing.standard, after: artwork)
        stack.setCustomSpacing(Theme.Spacing.standard, after: subtitleLabel)
        addSubview(stack)
        stack.pinEdges(to: layoutMarginsGuide, insets: .init(top: 8, leading: 0, bottom: 16, trailing: 0))
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 220),
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(title: String, subtitle: String, artworkURL: URL?, onPlay: @escaping () -> Void, onShuffle: @escaping () -> Void) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        artwork.setArtwork(artworkURL)
        self.onPlay = onPlay
        self.onShuffle = onShuffle
    }

    private static func button(title: String, symbol: String, prominent: Bool, action: @escaping () -> Void) -> UIButton {
        var configuration: UIButton.Configuration = prominent ? .tinted() : .gray()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.imagePadding = 6
        configuration.cornerStyle = .large
        configuration.buttonSize = .large
        return UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    }
}
#endif
