#if os(iOS)
import RazuCore
import RazuLibrary
import UIKit

/// Search across the library and every source (spec §8).
///
/// Empty field: recent searches and NetEase's trending list. With a query: scope capsules,
/// a best-match card, then one row per song with the same song on several sources merged.
final class SearchViewController: UICollectionViewController, UISearchResultsUpdating, UISearchBarDelegate {
    enum Scope: Int, CaseIterable {
        case all, library, netease, appleMusic

        var title: String {
            switch self {
            case .all: "全部"
            case .library: "资料库"
            case .netease: "网易云"
            case .appleMusic: "Apple Music"
            }
        }

        func includes(_ kind: SourceKind) -> Bool {
            switch self {
            case .all: true
            case .library: false
            case .netease: kind == .netease
            case .appleMusic: kind == .appleMusic
            }
        }
    }

    enum Section: Hashable {
        case recent, trending, best, songs, albums, artists
    }

    /// An album or artist seen in the results, with the songs that named it.
    struct Group: Hashable {
        var title: String
        var subtitle: String?
        var artworkURL: URL?
        var hits: [SearchHit]
    }

    enum Item: Hashable {
        case recent(String)
        case clearRecent
        case trending(Int, String)
        case best(MergedSearchResult)
        case song(MergedSearchResult)
        case library(LibraryTrack)
        case album(Group)
        case artist(Group)
    }

    private let context: AppContext
    private let searchController = UISearchController()
    private var scope = Scope.all
    private var query = ""
    private var trending: [String] = []
    private var results: [MergedSearchResult] = []
    private var libraryResults: [LibraryTrack] = []
    private var albums: [Group] = []
    private var artists: [Group] = []
    private var ownPlaylists: [Playlist] = []
    private var sources: [Source] = []
    private var isSearching = false
    private var searchTask: Task<Void, Never>?
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private static let scopeKind = "scope"

    init(context: AppContext) {
        self.context = context
        super.init(collectionViewLayout: UICollectionViewFlowLayout())
        title = "搜索"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task { [weak self, store = context.store] in
            self?.ownPlaylists = ((try? await store.playlists()) ?? []).filter { $0.kind == .razu }
        }
        collectionView.backgroundColor = .systemBackground
        collectionView.keyboardDismissMode = .onDrag
        searchController.searchResultsUpdater = self
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = "歌曲、艺人、专辑"
        searchController.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        collectionView.collectionViewLayout = makeLayout()
        configureDataSource()
        NotificationCenter.default.addObserver(self, selector: #selector(sourcesChanged), name: .razuSourcesDidChange, object: nil)
        applySnapshot()
        loadTrending()
    }

    @objc private func sourcesChanged() {
        loadTrending()
    }

    private func loadTrending() {
        let context = context
        Task { [weak self] in
            let sources = await context.sources()
            self?.sources = sources
            for source in sources {
                guard let provider = context.registry[source.id] as? any TrendingSearchProviding,
                      let words = try? await provider.trendingSearches(), !words.isEmpty
                else { continue }
                self?.trending = Array(words.prefix(10))
                break
            }
            self?.applySnapshot()
        }
    }

    /// Albums and artists named by the results, best-ranked first.
    private static func groups(from hits: [SearchHit]) -> (albums: [Group], artists: [Group]) {
        let ordered = hits.sorted { ($0.rank, $0.source.priority) < ($1.rank, $1.source.priority) }
        var albums: [String: Group] = [:]
        var artists: [String: Group] = [:]
        var albumOrder: [String] = []
        var artistOrder: [String] = []
        for hit in ordered {
            if let album = hit.track.album, !album.isEmpty {
                let key = "\(album)\u{1F}\(hit.track.artist)"
                if albums[key] == nil {
                    albumOrder.append(key)
                    albums[key] = Group(title: album, subtitle: hit.track.artist, artworkURL: hit.track.artworkURL, hits: [])
                }
                albums[key]?.hits.append(hit)
            }
            let artist = hit.track.artist
            if artists[artist] == nil {
                artistOrder.append(artist)
                artists[artist] = Group(title: artist, subtitle: "艺人", artworkURL: hit.track.artworkURL, hits: [])
            }
            artists[artist]?.hits.append(hit)
        }
        return (albumOrder.compactMap { albums[$0] }, artistOrder.compactMap { artists[$0] })
    }

    /// Opens the screen with a query already typed (used by screenshots and deep links).
    func show(query: String) {
        loadViewIfNeeded()
        searchController.searchBar.text = query
        updateSearchResults(for: searchController)
    }

    // MARK: Searching

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard text != query else { return }
        let wasEmpty = query.isEmpty
        query = text
        if wasEmpty != text.isEmpty {
            collectionView.setCollectionViewLayout(makeLayout(), animated: false)
        }
        search()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        context.preferences.rememberSearch(query)
    }

    private func search(debounce: Bool = true) {
        searchTask?.cancel()
        results = []
        libraryResults = []
        albums = []
        artists = []
        guard !query.isEmpty else {
            isSearching = false
            applySnapshot()
            return
        }
        isSearching = true
        applySnapshot()
        let query = query
        let scope = scope
        let context = context
        let store = context.store
        let registry = context.registry
        searchTask = Task { [weak self] in
            if debounce {
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard !Task.isCancelled else { return }
            let sources = await (try? store.sources()) ?? []
            let connectors: [(Source, any Searching)] = sources.compactMap { source in
                guard source.isEnabled, scope.includes(source.kind),
                      let searching = registry[source.id] as? any Searching
                else { return nil }
                return (source, searching)
            }
            async let library = Self.searchLibrary(query, store: store, enabled: scope == .all || scope == .library)
            let hits = await Self.searchSources(query, connectors: connectors)
            let libraryTracks = await library
            guard !Task.isCancelled, let self else { return }
            self.sources = sources
            results = SearchResultMerger().merge(hits)
            // Library songs already in the online results show once, as that result.
            let onlineKeys = Set(results.map(\.primary.track.matchKey))
            libraryResults = libraryTracks.filter { !onlineKeys.contains(MatchKey(title: $0.track.title, artist: $0.track.artist)) }
            (albums, artists) = Self.groups(from: hits)
            isSearching = false
            applySnapshot()
        }
    }

    private nonisolated static func searchSources(_ query: String, connectors: [(Source, any Searching)]) async -> [SearchHit] {
        await withTaskGroup(of: [SearchHit].self) { group in
            for (source, connector) in connectors {
                group.addTask {
                    let tracks = await (try? connector.search(query, limit: 20)) ?? []
                    return tracks.enumerated().map { SearchHit(source: source, track: $1, rank: $0) }
                }
            }
            var hits: [SearchHit] = []
            for await batch in group {
                hits += batch
            }
            return hits
        }
    }

    private nonisolated static func searchLibrary(_ query: String, store: LibraryStore, enabled: Bool) async -> [LibraryTrack] {
        guard enabled else { return [] }
        let tracks = await (try? store.tracks(order: .title)) ?? []
        return tracks.filter { track in
            [track.track.title, track.track.artist, track.track.album ?? ""].contains { $0.localizedStandardContains(query) }
        }
    }

    // MARK: Snapshot

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if query.isEmpty {
            let recent = context.preferences.recentSearches
            if !recent.isEmpty {
                snapshot.appendSections([.recent])
                snapshot.appendItems(recent.map(Item.recent) + [.clearRecent], toSection: .recent)
            }
            if !trending.isEmpty {
                snapshot.appendSections([.trending])
                snapshot.appendItems(trending.enumerated().map { Item.trending($0, $1) }, toSection: .trending)
            }
        } else {
            if let best = results.first {
                snapshot.appendSections([.best])
                snapshot.appendItems([.best(best)], toSection: .best)
            }
            let songs = results.dropFirst().map(Item.song) + libraryResults.map(Item.library)
            if !songs.isEmpty {
                snapshot.appendSections([.songs])
                snapshot.appendItems(songs, toSection: .songs)
            }
            if !albums.isEmpty {
                snapshot.appendSections([.albums])
                snapshot.appendItems(albums.prefix(6).map(Item.album), toSection: .albums)
            }
            if !artists.isEmpty {
                snapshot.appendSections([.artists])
                snapshot.appendItems(artists.prefix(6).map(Item.artist), toSection: .artists)
            }
        }
        dataSource.apply(snapshot, animatingDifferences: false)
        updateEmptyState(isEmpty: snapshot.numberOfItems == 0)
    }

    private func updateEmptyState(isEmpty: Bool) {
        guard isEmpty else {
            contentUnavailableConfiguration = nil
            return
        }
        if query.isEmpty {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "magnifyingglass")
            configuration.text = "搜索你的所有音乐"
            configuration.secondaryText = "资料库、网易云和 Apple Music 的结果会合在一起"
            contentUnavailableConfiguration = configuration
        } else if isSearching {
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        } else {
            var configuration = UIContentUnavailableConfiguration.search()
            configuration.text = "没有找到「\(query)」"
            configuration.secondaryText = scope == .all ? "换个关键词试试" : "试试在「全部」里搜索"
            configuration.directionalLayoutMargins.top = 80
            contentUnavailableConfiguration = configuration
        }
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        if !query.isEmpty {
            configuration.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(52)),
                elementKind: Self.scopeKind,
                alignment: .top
            )]
        }
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            guard let self, let section = dataSource.sectionIdentifier(for: index) else { return nil }
            if section == .best {
                let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(120))
                let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
                let layout = NSCollectionLayoutSection(group: group)
                layout.contentInsetsReference = .layoutMargins
                layout.contentInsets = .init(top: 0, leading: 0, bottom: 4, trailing: 0)
                return layout
            }
            var list = UICollectionLayoutListConfiguration(appearance: .plain)
            list.headerMode = .supplementary
            list.backgroundColor = .clear
            return .list(using: list, layoutEnvironment: environment)
        }, configuration: configuration)
    }

    private func configureDataSource() {
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        let best = UICollectionView.CellRegistration<BestMatchCell, MergedSearchResult> { cell, _, result in
            cell.configure(result)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] cell, _, indexPath in
            guard let self, let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
            var content = UIListContentConfiguration.prominentInsetGroupedHeader()
            content.text = switch section {
            case .recent: "最近搜索"
            case .trending: "热门搜索"
            case .best: nil
            case .songs: "歌曲"
            case .albums: "专辑"
            case .artists: "艺人"
            }
            cell.contentConfiguration = content
        }
        let scopeBar = UICollectionView.SupplementaryRegistration<CapsuleBar>(elementKind: Self.scopeKind) { [weak self] bar, _, _ in
            guard let self else { return }
            bar.configure(titles: Scope.allCases.map(\.title), selected: scope.rawValue) { [weak self] index in
                guard let self, let scope = Scope(rawValue: index), scope != self.scope else { return }
                self.scope = scope
                search(debounce: false)
            }
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            if case let .best(result) = item {
                return collectionView.dequeueConfiguredReusableCell(using: best, for: indexPath, item: result)
            }
            return collectionView.dequeueConfiguredReusableCell(using: row, for: indexPath, item: item)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            if kind == Self.scopeKind {
                return collectionView.dequeueConfiguredReusableSupplementary(using: scopeBar, for: indexPath)
            }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    private func configure(_ cell: UICollectionViewListCell, _ item: Item) {
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = .secondaryLabel
        cell.accessories = []
        switch item {
        case let .recent(text):
            content = .cell()
            content.text = text
            content.image = UIImage(systemName: "clock.arrow.circlepath")
            content.imageProperties.tintColor = .secondaryLabel
        case .clearRecent:
            content = .cell()
            content.text = "清除最近搜索"
            content.textProperties.color = .tintColor
        case let .trending(rank, text):
            content = .cell()
            content.text = text
            content.image = UIImage(systemName: "\(rank + 1).circle.fill")
            content.imageProperties.tintColor = rank < 3 ? .systemPink : .tertiaryLabel
        case let .song(result):
            content.text = result.primary.track.title
            content.secondaryText = result.primary.track.artist
            applyArtwork(result.primary.track.artworkURL, to: &content, item: item)
            cell.accessories = [moreAccessory { [weak self] in self?.songMenu(result) ?? UIMenu() }]
        case let .library(track):
            content.text = track.track.title
            content.secondaryText = track.track.artist
            applyArtwork(track.artworkURL, to: &content, item: item)
            cell.accessories = [moreAccessory { [weak self] in self?.libraryMenu(track) ?? UIMenu() }]
        case let .album(group), let .artist(group):
            content.text = group.title
            content.secondaryText = group.subtitle
            applyArtwork(group.artworkURL, to: &content, item: item)
            if case .artist = item {
                content.imageProperties.cornerRadius = Theme.Size.rowArtwork / 2
            }
            cell.accessories = [.disclosureIndicator()]
        case .best:
            break
        }
        cell.contentConfiguration = content
    }

    private func applyArtwork(_ url: URL?, to content: inout UIListContentConfiguration, item: Item) {
        let size = CGSize(width: Theme.Size.rowArtwork, height: Theme.Size.rowArtwork)
        content.imageProperties.maximumSize = size
        content.imageProperties.reservedLayoutSize = size
        content.imageProperties.cornerRadius = Theme.Radius.thumbnail
        content.image = ArtworkProvider.cachedImage(for: url) ?? UIImage(systemName: "music.note")
        guard let url, ArtworkProvider.cachedImage(for: url) == nil else { return }
        Task { [weak self] in
            guard await ArtworkProvider.image(for: url) != nil, let self else { return }
            var snapshot = dataSource.snapshot()
            guard snapshot.indexOfItem(item) != nil else { return }
            snapshot.reconfigureItems([item])
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    // MARK: Actions

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        switch item {
        case let .recent(text), let .trending(_, text):
            searchController.isActive = true
            context.preferences.rememberSearch(text)
            show(query: text)
        case .clearRecent:
            context.preferences.recentSearches = []
            applySnapshot()
        case let .best(result), let .song(result):
            context.preferences.rememberSearch(query)
            play(result.all)
        case let .album(group), let .artist(group):
            context.preferences.rememberSearch(query)
            let store = context.store
            let hits = group.hits
            let content = TrackListViewController.Content.remote(title: group.title, load: {
                var rows: [TrackRow] = []
                for hit in hits {
                    rows += try await RemoteTracks.rows([hit.track], from: hit.source.id, store: store)
                }
                var seen: Set<String> = []
                return rows.filter { seen.insert($0.id).inserted }
            })
            navigationController?.pushViewController(TrackListViewController(content: content, context: context), animated: true)
        case let .library(track):
            context.preferences.rememberSearch(query)
            let quality = context.preferences.streamingQuality
            context.player.play([TrackRow(track).queueItem(sources: sources, policy: nil, quality: quality)], from: .init(title: "搜索"))
        }
    }

    /// Saves every version of the song to the library (so fallback works), then plays it,
    /// starting with `pinned` when the user picked a specific version.
    private func play(_ hits: [SearchHit], pinning pinned: SearchHit? = nil) {
        withQueueItem(hits, pinning: pinned) { [context] item in
            context.player.play([item], from: .init(title: "搜索"))
        }
    }

    /// Saves every version of the song (so fallback works) and hands back a queue item,
    /// starting with `pinned` when the user picked a specific version.
    private func withQueueItem(_ hits: [SearchHit], pinning pinned: SearchHit? = nil, _ body: @escaping (QueueItem) -> Void) {
        let context = context
        Task { [weak self] in
            do {
                guard let resolved = try await Self.resolve(hits, pinning: pinned, store: context.store), let self else { return }
                var item = resolved.row.queueItem(sources: sources, policy: nil, quality: context.preferences.streamingQuality)
                if let pinnedVariant = resolved.pinned, let index = item.candidates.firstIndex(where: { $0.id == pinnedVariant }) {
                    item.candidates.insert(item.candidates.remove(at: index), at: 0)
                }
                body(item)
            } catch {
                self?.presentError(error)
            }
        }
    }

    private static func resolve(
        _ hits: [SearchHit],
        pinning pinned: SearchHit?,
        store: LibraryStore
    ) async throws -> (row: TrackRow, pinned: TrackVariant.ID?)? {
        var trackID: Track.ID?
        var pinnedVariant: TrackVariant.ID?
        for hit in hits {
            let variant = try await store.ingest(hit.track, from: hit.source.id)
            trackID = trackID ?? variant.trackID
            if hit == pinned {
                pinnedVariant = variant.id
            }
        }
        guard let trackID, let track = try await store.track(trackID) else { return nil }
        let variants = try await store.variants(of: trackID)
        return (TrackRow(LibraryTrack(track: track, variants: variants)), pinnedVariant)
    }

    // MARK: Menus

    private func moreAccessory(_ menu: @escaping () -> UIMenu) -> UICellAccessory {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        button.tintColor = .secondaryLabel
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "更多"
        // Built on open, so the menu always reflects the current playlists.
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { completion in completion(menu().children) }])
        return .customView(configuration: .init(customView: button, placement: .trailing(), reservedLayoutWidth: .actual))
    }

    private func libraryMenu(_ track: LibraryTrack) -> UIMenu {
        var menu = TrackMenu(row: TrackRow(track), context: context, sources: sources, playlist: nil, ownPlaylists: ownPlaylists, presenter: self)
        menu.showArtist = { [weak self] track in
            guard let self else { return }
            navigationController?.pushViewController(TrackListViewController(content: .artist(track.artist), context: context), animated: true)
        }
        return menu.make()
    }

    /// The same shape as the song menu everywhere else; actions save the song first.
    private func songMenu(_ result: MergedSearchResult) -> UIMenu {
        let player = context.player
        let hits = result.all
        let playNext = UIAction(title: "下一首播放", image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward")) { [weak self] _ in
            self?.withQueueItem(hits) { player.playNext([$0]) }
        }
        let enqueue = UIAction(title: "加入队列", image: UIImage(systemName: "text.line.last.and.arrowtriangle.forward")) { [weak self] _ in
            self?.withQueueItem(hits) { player.append([$0]) }
        }
        let quick = UIMenu(options: .displayInline, children: [playNext, enqueue])
        quick.preferredElementSize = .medium
        let store = context.store
        let add = UIMenu(title: "添加到歌单", image: UIImage(systemName: "text.badge.plus"), children: ownPlaylists.map { playlist in
            UIAction(title: playlist.name, image: UIImage(systemName: "music.note.list")) { [weak self] _ in
                self?.withQueueItem(hits) { item in
                    Task { try? await store.append([item.track.id], to: playlist.id) }
                    self?.showBanner(.init(message: "已添加到「\(playlist.name)」"))
                }
            }
        })
        return UIMenu(children: [quick, add, versionsMenu(result)])
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, let item = dataSource.itemIdentifier(for: indexPath) else { return nil }
        switch item {
        case let .best(result), let .song(result):
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                self?.songMenu(result)
            }
        case let .library(track):
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                self?.libraryMenu(track)
            }
        default:
            return nil
        }
    }

    /// "长按看全部版本": each source's copy, playable on its own.
    private func versionsMenu(_ result: MergedSearchResult) -> UIMenu {
        let versions = result.all.map { hit in
            var details = [hit.track.quality?.label, hit.track.duration?.clockText].compactMap(\.self)
            if hit == result.primary {
                details.insert("默认", at: 0)
            }
            let action = UIAction(title: hit.source.displayName, image: UIImage(systemName: hit.source.kind.symbolName)) { [weak self] _ in
                self?.play(result.all, pinning: hit)
            }
            action.subtitle = details.joined(separator: " · ")
            return action
        }
        return UIMenu(title: "播放来源", subtitle: result.primary.source.displayName, image: UIImage(systemName: "square.stack.3d.up"), children: versions)
    }
}

/// The big "最佳匹配" card at the top of results.
final class BestMatchCell: UICollectionViewCell {
    private let artwork = ArtworkView(cornerRadius: Theme.Radius.miniArtwork)
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let captionLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemBackground
        contentView.roundCorners(Theme.Radius.card)
        captionLabel.text = "最佳匹配"
        captionLabel.font = .preferred(.footnote, weight: .semibold)
        captionLabel.textColor = .secondaryLabel
        titleLabel.font = .preferred(.title3, weight: .semibold)
        titleLabel.numberOfLines = 2
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .secondaryLabel
        for label in [captionLabel, titleLabel, detailLabel] {
            label.adjustsFontForContentSizeCategory = true
        }

        let play = UIImageView(image: UIImage(systemName: "play.circle.fill"))
        play.preferredSymbolConfiguration = .init(pointSize: 30)
        play.tintColor = .tintColor
        play.setContentHuggingPriority(.required, for: .horizontal)

        let labels = UIStackView(arrangedSubviews: [captionLabel, titleLabel, detailLabel])
        labels.axis = .vertical
        labels.spacing = 2
        let row = UIStackView(arrangedSubviews: [artwork, labels, play])
        row.spacing = Theme.Spacing.medium
        row.alignment = .center
        contentView.addSubview(row)
        row.pinEdges(to: contentView, insets: .init(top: 14, leading: 14, bottom: 14, trailing: 16))
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 88),
            artwork.heightAnchor.constraint(equalToConstant: 88),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(_ result: MergedSearchResult) {
        let track = result.primary.track
        titleLabel.text = track.title
        detailLabel.text = ["歌曲", track.artist, track.album].compactMap(\.self).joined(separator: " · ")
        artwork.setArtwork(track.artworkURL)
        accessibilityLabel = "最佳匹配，\(track.title)，\(track.artist)"
    }
}
#endif
