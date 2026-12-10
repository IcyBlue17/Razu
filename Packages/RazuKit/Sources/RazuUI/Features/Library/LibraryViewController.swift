#if os(iOS)
import RazuCore
import RazuLibrary
import UIKit

/// The library: capsule categories at the top, then a grid or a list.
///
/// Sort and view options live in the navigation bar menu (spec §2, §15). Pull to refresh
/// re-syncs account playlists.
final class LibraryViewController: UICollectionViewController {
    enum Category: Int, CaseIterable {
        case playlists, albums, artists, songs, downloads

        var title: String {
            switch self {
            case .playlists: "歌单"
            case .albums: "专辑"
            case .artists: "艺人"
            case .songs: "歌曲"
            case .downloads: "已下载"
            }
        }
    }

    enum ViewMode: String { case grid, list }

    enum Item: Hashable {
        case liked(count: Int)
        case playlist(Playlist)
        case album(AlbumSummary)
        case artist(ArtistSummary)
        case song(LibraryTrack)
    }

    private let context: AppContext
    private var category = Category.playlists
    private var viewMode = ViewMode.grid
    private var songOrder = LibraryStore.TrackOrder.recentlyAdded
    private var playlists: [Playlist] = []
    private var tracks: [LibraryTrack] = []
    private var albums: [AlbumSummary] = []
    private var artists: [ArtistSummary] = []
    private var sources: [Source] = []
    private var dataSource: UICollectionViewDiffableDataSource<Int, Item>!
    private var playlistObservation: Task<Void, Never>?
    private var trackObservation: Task<Void, Never>?

    init(context: AppContext) {
        self.context = context
        super.init(collectionViewLayout: UICollectionViewFlowLayout())
        title = "资料库"
        navigationItem.largeTitleDisplayMode = .always
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .systemBackground
        collectionView.collectionViewLayout = makeLayout()
        collectionView.refreshControl = UIRefreshControl(frame: .zero, primaryAction: UIAction { [weak self] _ in
            self?.syncAccounts()
        })
        configureDataSource()
        updateMenu()
        startObserving()
        NotificationCenter.default.addObserver(self, selector: #selector(sourcesChanged), name: .razuSourcesDidChange, object: nil)
    }

    /// Songs resolve against the configured sources, so refresh them when sources change.
    @objc private func sourcesChanged() {
        Task { [weak self] in
            guard let self else { return }
            sources = await context.sources()
            applySnapshot()
        }
    }

    // MARK: Layout

    private var showsGrid: Bool {
        viewMode == .grid && [.playlists, .albums, .artists].contains(category)
    }

    private func makeLayout() -> UICollectionViewLayout {
        return UICollectionViewCompositionalLayout { [weak self] _, environment in
            guard let self else { return nil }
            let section: NSCollectionLayoutSection
            if showsGrid {
                let columns = environment.container.effectiveContentSize.width > 500 ? 3 : 2
                let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(220)))
                let group = NSCollectionLayoutGroup.horizontal(
                    layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(220)),
                    repeatingSubitem: item,
                    count: columns
                )
                group.interItemSpacing = .fixed(Theme.Spacing.standard)
                section = NSCollectionLayoutSection(group: group)
                section.interGroupSpacing = Theme.Spacing.large
                // Align with the large title: content sits on the layout margins.
                section.contentInsetsReference = .layoutMargins
                section.contentInsets = .init(top: Theme.Spacing.small, leading: 0, bottom: Theme.Spacing.section, trailing: 0)
            } else {
                var list = UICollectionLayoutListConfiguration(appearance: .plain)
                list.backgroundColor = .clear
                section = .list(using: list, layoutEnvironment: environment)
            }
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(52)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top
            )
            section.boundarySupplementaryItems = [header]
            // The capsule bar spans the full width and insets itself.
            section.supplementaryContentInsetsReference = .none
            return section
        }
    }

    // MARK: Data

    private func configureDataSource() {
        let cover = UICollectionView.CellRegistration<CoverCell, Item> { cell, _, item in
            switch item {
            case let .liked(count):
                cell.configure(title: "喜欢的音乐", subtitle: "\(count) 首", artworkURL: nil, placeholderSymbol: "heart.fill")
            case let .playlist(playlist):
                cell.configure(
                    title: playlist.name,
                    subtitle: Self.subtitle(for: playlist),
                    artworkURL: playlist.artworkURL,
                    placeholderSymbol: "music.note.list"
                )
            case let .album(album):
                cell.configure(title: album.title, subtitle: album.artist, artworkURL: album.artworkURL, placeholderSymbol: "square.stack")
            case let .artist(artist):
                cell.configure(
                    title: artist.name,
                    subtitle: nil,
                    artworkURL: artist.artworkURL,
                    round: true,
                    placeholderSymbol: "music.mic"
                )
            case .song:
                break
            }
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, with: item)
        }
        let header = UICollectionView.SupplementaryRegistration<CapsuleBar>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] bar, _, _ in
            guard let self else { return }
            bar.configure(titles: Category.allCases.map(\.title), selected: category.rawValue) { [weak self] index in
                if let category = Category(rawValue: index) {
                    self?.select(category)
                }
            }
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, indexPath, item in
            if self?.showsGrid == true {
                collectionView.dequeueConfiguredReusableCell(using: cover, for: indexPath, item: item)
            } else {
                collectionView.dequeueConfiguredReusableCell(using: row, for: indexPath, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    private static func subtitle(for playlist: Playlist) -> String {
        switch playlist.kind {
        case .razu: "Razu 歌单"
        case .mirrored: playlist.syncMode == .none ? "已断开同步" : "同步的歌单"
        }
    }

    private func configure(_ cell: UICollectionViewListCell, with item: Item) {
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = .secondaryLabel
        let size = CGSize(width: Theme.Size.rowArtwork, height: Theme.Size.rowArtwork)
        content.imageProperties.maximumSize = size
        content.imageProperties.reservedLayoutSize = size
        content.imageProperties.cornerRadius = Theme.Radius.thumbnail
        var url: URL?
        switch item {
        case let .liked(count):
            content.text = "喜欢的音乐"
            content.secondaryText = "\(count) 首"
            content.image = UIImage(systemName: "heart.fill")
            content.imageProperties.tintColor = .systemPink
        case let .playlist(playlist):
            content.text = playlist.name
            content.secondaryText = Self.subtitle(for: playlist)
            url = playlist.artworkURL
        case let .album(album):
            content.text = album.title
            content.secondaryText = album.artist
            url = album.artworkURL
        case let .artist(artist):
            content.text = artist.name
            content.secondaryText = "\(artist.trackCount) 首"
            url = artist.artworkURL
            content.imageProperties.cornerRadius = Theme.Size.rowArtwork / 2
        case let .song(track):
            content.text = track.track.title
            content.secondaryText = track.track.artist
            url = track.artworkURL
        }
        if let url {
            content.image = ArtworkProvider.cachedImage(for: url) ?? UIImage(systemName: "music.note")
            if ArtworkProvider.cachedImage(for: url) == nil {
                reloadWhenLoaded(url, item: item)
            }
        }
        cell.contentConfiguration = content
        if case .song = item {
            cell.accessories = []
        } else {
            cell.accessories = [.disclosureIndicator()]
        }
    }

    private func reloadWhenLoaded(_ url: URL, item: Item) {
        Task { [weak self] in
            guard await ArtworkProvider.image(for: url) != nil, let self else { return }
            var snapshot = dataSource.snapshot()
            guard snapshot.indexOfItem(item) != nil else { return }
            snapshot.reconfigureItems([item])
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    private func startObserving() {
        let store = context.store
        let context = context
        playlistObservation = Task { [weak self] in
            self?.sources = await context.sources()
            do {
                for try await playlists in store.observePlaylists() {
                    guard let self else { return }
                    self.playlists = playlists
                    if category == .playlists {
                        applySnapshot()
                    }
                }
            } catch {
                self?.presentError(error)
            }
        }
        observeTracks()
    }

    /// Tracks drive albums, artists, songs and the liked count, so one observation covers them.
    private func observeTracks() {
        let store = context.store
        let order = songOrder
        trackObservation?.cancel()
        trackObservation = Task { [weak self] in
            do {
                for try await tracks in store.observeTracks(order: order) {
                    let albums = try await store.albums()
                    let artists = try await store.artists()
                    guard let self else { return }
                    self.tracks = tracks
                    self.albums = albums
                    self.artists = artists
                    applySnapshot()
                }
            } catch is CancellationError {
            } catch {
                self?.presentError(error)
            }
        }
    }

    private var items: [Item] {
        switch category {
        case .playlists:
            [.liked(count: tracks.count(where: \.track.isLiked))] + playlists.map(Item.playlist)
        case .albums: albums.map(Item.album)
        case .artists: artists.map(Item.artist)
        case .songs: tracks.map(Item.song)
        case .downloads: []
        }
    }

    private func applySnapshot(animated: Bool = false) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
        snapshot.appendSections([0])
        snapshot.appendItems(items)
        dataSource.apply(snapshot, animatingDifferences: animated)
        updateEmptyState()
    }

    private func updateEmptyState() {
        let isEmpty = switch category {
        case .playlists: playlists.isEmpty && tracks.isEmpty
        default: items.isEmpty
        }
        guard isEmpty else {
            contentUnavailableConfiguration = nil
            return
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        switch category {
        case .downloads:
            configuration.image = UIImage(systemName: "arrow.down.circle")
            configuration.text = "还没有下载的歌"
            configuration.secondaryText = "长按网易云或本机的歌，选「下载」即可离线听"
        case .playlists:
            configuration.image = UIImage(systemName: "music.note.list")
            configuration.text = "资料库是空的"
            configuration.secondaryText = "连接一个音乐来源，歌单会自动同步过来"
            var button = UIButton.Configuration.filled()
            button.title = "新建歌单"
            button.cornerStyle = .capsule
            configuration.button = button
            configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.createPlaylist() }
        default:
            configuration.image = UIImage(systemName: "music.note")
            configuration.text = "这里还没有内容"
            configuration.secondaryText = "连接音乐来源后，歌曲会出现在这里"
        }
        // Leave room for the category bar so the user can still switch away.
        configuration.directionalLayoutMargins.top = 120
        contentUnavailableConfiguration = configuration
    }

    private func select(_ category: Category) {
        guard category != self.category else { return }
        self.category = category
        collectionView.collectionViewLayout.invalidateLayout()
        applySnapshot()
        updateMenu()
    }

    // MARK: Menu

    private func updateMenu() {
        var sections: [UIMenuElement] = []
        if category == .songs {
            let orders: [(LibraryStore.TrackOrder, String)] = [(.recentlyAdded, "最近添加"), (.title, "歌名"), (.artist, "艺人")]
            sections.append(UIMenu(title: "排序", options: .displayInline, children: orders.map { order, title in
                UIAction(title: title, state: order == songOrder ? .on : .off) { [weak self] _ in
                    self?.songOrder = order
                    self?.observeTracks()
                    self?.updateMenu()
                }
            }))
        }
        if [.playlists, .albums, .artists].contains(category) {
            sections.append(UIMenu(title: "显示", options: .displayInline, children: [
                UIAction(
                    title: "网格",
                    image: UIImage(systemName: "square.grid.2x2"),
                    state: viewMode == .grid ? .on : .off
                ) { [weak self] _ in
                    self?.setViewMode(.grid)
                },
                UIAction(title: "列表", image: UIImage(systemName: "list.bullet"), state: viewMode == .list ? .on : .off) { [weak self] _ in
                    self?.setViewMode(.list)
                },
            ]))
        }
        sections.append(UIMenu(options: .displayInline, children: [
            UIAction(title: "新建歌单", image: UIImage(systemName: "plus")) { [weak self] _ in self?.createPlaylist() },
        ]))
        let button = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: sections))
        button.accessibilityLabel = "排序与显示"
        navigationItem.rightBarButtonItem = button
    }

    private func setViewMode(_ mode: ViewMode) {
        viewMode = mode
        collectionView.collectionViewLayout.invalidateLayout()
        var snapshot = dataSource.snapshot()
        snapshot.reloadSections([0])
        dataSource.apply(snapshot, animatingDifferences: false)
        updateMenu()
    }

    private func createPlaylist() {
        let store = context.store
        promptForPlaylistName { [weak self] name in
            Task {
                do {
                    let playlist = try await store.createPlaylist(named: name)
                    self?.open(.playlist(playlist))
                } catch {
                    self?.presentError(error)
                }
            }
        }
    }

    private func syncAccounts() {
        let context = context
        Task { [weak self] in
            var failures = 0
            for connector in context.registry.all {
                guard let provider = connector as? any PlaylistProviding else { continue }
                do {
                    _ = try await context.synchronizer.syncAll(from: provider)
                } catch {
                    failures += 1
                }
            }
            self?.collectionView.refreshControl?.endRefreshing()
            if failures > 0 {
                self?.showBanner(.init(message: "有 \(failures) 个来源同步失败"))
            }
        }
    }

    // MARK: Selection

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        open(item)
    }

    private func open(_ item: Item) {
        let content: TrackListViewController.Content
        switch item {
        case .liked: content = .liked
        case let .playlist(playlist): content = .playlist(playlist)
        case let .album(album): content = .album(title: album.title, artist: album.artist)
        case let .artist(artist): content = .artist(artist.name)
        case let .song(track):
            playSongs(from: track)
            return
        }
        navigationController?.pushViewController(TrackListViewController(content: content, context: context), animated: true)
    }

    private func playSongs(from track: LibraryTrack) {
        let quality = context.preferences.streamingQuality
        let rows = tracks.map(TrackRow.init)
        let start = rows.firstIndex { $0.track.id == track.id } ?? 0
        context.player.play(
            rows.map { $0.queueItem(sources: sources, policy: nil, quality: quality) },
            startingAt: start,
            from: .init(title: "歌曲")
        )
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let item = dataSource.itemIdentifier(for: indexPath) else { return nil }
        switch item {
        case let .song(track):
            let ownPlaylists = playlists.filter { $0.kind == .razu }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                guard let self else { return nil }
                return TrackMenu(
                    row: TrackRow(track),
                    context: context,
                    sources: sources,
                    playlist: nil,
                    ownPlaylists: ownPlaylists,
                    presenter: self
                ).make()
            }
        case let .playlist(playlist):
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                self?.playlistMenu(playlist)
            }
        default:
            return nil
        }
    }

    private func playlistMenu(_ playlist: Playlist) -> UIMenu {
        let store = context.store
        var actions: [UIMenuElement] = [
            UIAction(title: "打开", image: UIImage(systemName: "music.note.list")) { [weak self] _ in self?.open(.playlist(playlist)) },
        ]
        if playlist.kind == .mirrored, playlist.syncMode != .none {
            actions.append(UIAction(title: "断开同步，改为 Razu 歌单", image: UIImage(systemName: "link.badge.plus")) { _ in
                Task { try? await store.detachPlaylist(playlist.id) }
            })
        }
        actions.append(UIAction(title: "删除歌单", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
            Task { try? await store.deletePlaylist(playlist.id) }
        })
        return UIMenu(children: actions)
    }
}

#endif
