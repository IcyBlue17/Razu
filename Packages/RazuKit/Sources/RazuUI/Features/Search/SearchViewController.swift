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
        case recent, trending, best, songs, library
    }

    enum Item: Hashable {
        case recent(String)
        case clearRecent
        case trending(Int, String)
        case best(MergedSearchResult)
        case song(MergedSearchResult)
        case library(LibraryTrack)
    }

    private let context: AppContext
    private let searchController = UISearchController()
    private var scope = Scope.all
    private var query = ""
    private var trending: [String] = []
    private var results: [MergedSearchResult] = []
    private var libraryResults: [LibraryTrack] = []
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
            libraryResults = libraryTracks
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
            if results.count > 1 {
                snapshot.appendSections([.songs])
                snapshot.appendItems(results.dropFirst().map(Item.song), toSection: .songs)
            }
            if !libraryResults.isEmpty {
                snapshot.appendSections([.library])
                snapshot.appendItems(libraryResults.map(Item.library), toSection: .library)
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
                layout.contentInsets = .init(top: 0, leading: 16, bottom: 12, trailing: 16)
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
            case .library: "资料库"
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
        case let .library(track):
            content.text = track.track.title
            content.secondaryText = track.track.artist
            applyArtwork(track.artworkURL, to: &content, item: item)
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
        case let .library(track):
            context.preferences.rememberSearch(query)
            let quality = context.preferences.streamingQuality
            context.player.play([TrackRow(track).queueItem(sources: sources, policy: nil, quality: quality)], from: .init(title: "搜索"))
        }
    }

    /// Saves every version of the song to the library (so fallback works), then plays it,
    /// starting with `pinned` when the user picked a specific version.
    private func play(_ hits: [SearchHit], pinning pinned: SearchHit? = nil) {
        let context = context
        Task { [weak self] in
            do {
                var trackID: Track.ID?
                var pinnedVariant: TrackVariant.ID?
                for hit in hits {
                    let variant = try await context.store.ingest(hit.track, from: hit.source.id)
                    trackID = trackID ?? variant.trackID
                    if hit == pinned {
                        pinnedVariant = variant.id
                    }
                }
                guard let trackID, let track = try await context.store.track(trackID) else { return }
                let variants = try await context.store.variants(of: trackID)
                guard let self else { return }
                let row = TrackRow(LibraryTrack(track: track, variants: variants))
                var item = row.queueItem(sources: sources, policy: nil, quality: context.preferences.streamingQuality)
                if let pinnedVariant, let index = item.candidates.firstIndex(where: { $0.id == pinnedVariant }) {
                    item.candidates.insert(item.candidates.remove(at: index), at: 0)
                }
                context.player.play([item], from: .init(title: "搜索"))
            } catch {
                self?.presentError(error)
            }
        }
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
                self?.versionsMenu(result)
            }
        case let .library(track):
            let context = context
            let sources = sources
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
                TrackMenu(row: TrackRow(track), context: context, sources: sources, playlist: nil, ownPlaylists: [], presenter: self).make()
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
        return UIMenu(children: [
            UIAction(title: "播放", image: UIImage(systemName: "play")) { [weak self] _ in self?.play(result.all) },
            UIMenu(title: "全部版本", image: UIImage(systemName: "square.stack.3d.up"), children: versions),
        ])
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
