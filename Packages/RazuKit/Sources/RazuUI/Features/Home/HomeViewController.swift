#if os(iOS)
import Observation
import RazuCore
import RazuLibrary
import RazuPlayback
import UIKit

/// Home: continue listening, each source's recommendations, and recently added songs.
/// With no sources yet it is the onboarding: a welcome card and three connect cards (spec §5).
final class HomeViewController: UICollectionViewController {
    enum Section: Hashable {
        case welcome
        case connect
        case continueListening
        case shelf(Source.ID)
        case recentlyAdded
        case more
    }

    enum Item: Hashable {
        case welcome
        case connect(SourceKind)
        case continueListening(ContinueCell.Model)
        case recommendation(Source.ID, Recommendation)
        case recent(LibraryTrack)
        case connectMore
    }

    private struct Shelf {
        var source: Source
        var items: [Recommendation]
    }

    private let context: AppContext
    private var sources: [Source] = []
    private var shelves: [Shelf] = []
    private var recent: [LibraryTrack] = []
    private var lastPlay: RecentPlay?
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    private var loadTask: Task<Void, Never>?
    private let glow = TopGlowView()

    init(context: AppContext) {
        self.context = context
        super.init(collectionViewLayout: UICollectionViewFlowLayout())
        title = Self.greeting()
        tabBarItem.title = "首页"
        navigationItem.largeTitleDisplayMode = .always
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func greeting(at date: Date = .now) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5 ..< 11: "早上好"
        case 11 ..< 14: "中午好"
        case 14 ..< 18: "下午好"
        default: "晚上好"
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .systemBackground
        collectionView.backgroundView = glow
        collectionView.collectionViewLayout = makeLayout()
        collectionView.refreshControl = UIRefreshControl(frame: .zero, primaryAction: UIAction { [weak self] _ in self?.reload() })

        let avatar = UIBarButtonItem(
            image: UIImage(systemName: "person.crop.circle"),
            primaryAction: UIAction { [weak self] _ in self?.presentSettings() }
        )
        avatar.accessibilityLabel = "设置"
        navigationItem.rightBarButtonItem = avatar

        configureDataSource()
        NotificationCenter.default.addObserver(self, selector: #selector(sourcesChanged), name: .razuSourcesDidChange, object: nil)
        observePlayer()
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        title = Self.greeting()
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        glow.track(scrollView)
    }

    @objc private func sourcesChanged() {
        reload()
    }

    /// Keeps the continue card's play/pause glyph honest.
    private func observePlayer() {
        withObservationTracking {
            _ = context.player.state
            _ = context.player.queue.current
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.applySnapshot()
                self?.observePlayer()
            }
        }
    }

    // MARK: Loading

    private func reload() {
        loadTask?.cancel()
        let store = context.store
        let registry = context.registry
        loadTask = Task { [weak self] in
            let sources = await (try? store.sources()) ?? []
            async let recent = await (try? store.tracks(order: .recentlyAdded, limit: 12)) ?? []
            async let lastPlay = try? await store.lastPlay()
            let shelves = await Self.loadShelves(sources: sources, registry: registry)
            let (recentTracks, last) = await (recent, lastPlay)
            guard let self, !Task.isCancelled else { return }
            self.sources = sources
            self.shelves = shelves
            self.recent = recentTracks
            self.lastPlay = last
            applySnapshot()
            collectionView.refreshControl?.endRefreshing()
        }
    }

    private nonisolated static func loadShelves(sources: [Source], registry: SourceRegistry) async -> [Shelf] {
        await withTaskGroup(of: (Int, Shelf?).self) { group in
            for (index, source) in sources.enumerated() where source.isEnabled {
                guard let provider = registry[source.id] as? any RecommendationProviding else { continue }
                group.addTask {
                    let items = await (try? provider.recommendations()) ?? []
                    return (index, items.isEmpty ? nil : Shelf(source: source, items: items))
                }
            }
            var shelves: [(Int, Shelf)] = []
            for await (index, shelf) in group {
                if let shelf {
                    shelves.append((index, shelf))
                }
            }
            return shelves.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: Snapshot

    private var continueModel: ContinueCell.Model? {
        let player = context.player
        if let current = player.queue.current {
            let artwork = current.candidates.lazy.compactMap(\.artworkURL).first
            let from = player.origin.map { " · \($0.title)" } ?? ""
            return .init(
                title: current.track.title,
                subtitle: current.track.artist + from,
                artworkURL: artwork,
                isPlaying: player.state == .playing
            )
        }
        guard let lastPlay else { return nil }
        let from = lastPlay.playlist.map { " · \($0.name)" } ?? ""
        return .init(
            title: lastPlay.track.track.title,
            subtitle: lastPlay.track.track.artist + from,
            artworkURL: lastPlay.track.artworkURL,
            isPlaying: false
        )
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if sources.isEmpty {
            snapshot.appendSections([.welcome, .connect])
            snapshot.appendItems([.welcome], toSection: .welcome)
            snapshot.appendItems(SourceKind.allCases.map(Item.connect), toSection: .connect)
        } else {
            if let continueModel {
                snapshot.appendSections([.continueListening])
                snapshot.appendItems([.continueListening(continueModel)], toSection: .continueListening)
            }
            for shelf in shelves {
                snapshot.appendSections([.shelf(shelf.source.id)])
                snapshot.appendItems(shelf.items.map { .recommendation(shelf.source.id, $0) }, toSection: .shelf(shelf.source.id))
            }
            if !recent.isEmpty {
                snapshot.appendSections([.recentlyAdded])
                snapshot.appendItems(recent.map(Item.recent), toSection: .recentlyAdded)
            }
            if Set(sources.map(\.kind)).count < SourceKind.allCases.count {
                snapshot.appendSections([.more])
                snapshot.appendItems([.connectMore], toSection: .more)
            }
        }
        dataSource.apply(snapshot, animatingDifferences: dataSource.snapshot().numberOfItems > 0)
    }

    // MARK: Layout

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = Theme.Spacing.section
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, environment in
            guard let self, let section = dataSource.sectionIdentifier(for: index) else { return nil }
            return layoutSection(for: section, environment: environment)
        }, configuration: configuration)
    }

    private func layoutSection(for section: Section, environment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let inset = environment.container.effectiveContentSize.width > 500 ? 28.0 : Theme.Spacing.large
        switch section {
        case .welcome, .connect, .continueListening, .more:
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(80))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
            let layout = NSCollectionLayoutSection(group: group)
            layout.interGroupSpacing = Theme.Spacing.medium
            layout.contentInsets = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
            return layout
        case .shelf, .recentlyAdded:
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(200)))
            let group = NSCollectionLayoutGroup.vertical(
                layoutSize: .init(widthDimension: .absolute(Theme.Size.shelfArtwork), heightDimension: .estimated(200)),
                subitems: [item]
            )
            let layout = NSCollectionLayoutSection(group: group)
            layout.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
            layout.interGroupSpacing = Theme.Spacing.medium
            layout.contentInsets = .init(top: Theme.Spacing.small, leading: inset, bottom: 0, trailing: inset)
            layout.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(28)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .topLeading
            )]
            return layout
        }
    }

    private func configureDataSource() {
        let welcome = UICollectionView.CellRegistration<WelcomeCell, Item> { _, _, _ in }
        let connect = UICollectionView.CellRegistration<ConnectCell, SourceKind> { cell, _, kind in cell.configure(kind) }
        let continueCard = UICollectionView.CellRegistration<ContinueCell, ContinueCell.Model> { cell, _, model in cell.configure(model) }
        let cover = UICollectionView.CellRegistration<CoverCell, Item> { cell, _, item in
            switch item {
            case let .recommendation(_, recommendation):
                cell.configure(title: recommendation.title, subtitle: recommendation.subtitle, artworkURL: recommendation.artworkURL)
            case let .recent(track):
                cell.configure(title: track.track.title, subtitle: track.track.artist, artworkURL: track.artworkURL)
            default:
                break
            }
        }
        let more = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = "连接更多来源"
            content.textProperties.color = .tintColor
            content.image = UIImage(systemName: "plus.circle")
            cell.contentConfiguration = content
            var background = UIBackgroundConfiguration.listCell()
            background.backgroundColor = .secondarySystemGroupedBackground
            background.cornerRadius = Theme.Radius.card
            cell.backgroundConfiguration = background
        }
        let header = UICollectionView.SupplementaryRegistration<SectionHeaderView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            guard let self, let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
            switch section {
            case let .shelf(id):
                let source = sources.first { $0.id == id }
                view.configure(title: source?.kind == .netease ? "每日推荐" : "为你推荐", caption: source?.displayName)
            case .recentlyAdded:
                view.configure(title: "最近添加", caption: nil)
            default:
                view.configure(title: "", caption: nil)
            }
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            switch item {
            case .welcome:
                collectionView.dequeueConfiguredReusableCell(using: welcome, for: indexPath, item: item)
            case let .connect(kind):
                collectionView.dequeueConfiguredReusableCell(using: connect, for: indexPath, item: kind)
            case let .continueListening(model):
                collectionView.dequeueConfiguredReusableCell(using: continueCard, for: indexPath, item: model)
            case .recommendation, .recent:
                collectionView.dequeueConfiguredReusableCell(using: cover, for: indexPath, item: item)
            case .connectMore:
                collectionView.dequeueConfiguredReusableCell(using: more, for: indexPath, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    // MARK: Actions

    override func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .welcome
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        switch item {
        case .welcome:
            break
        case let .connect(kind):
            presentSetup(kind)
        case .connectMore:
            presentSettings()
        case .continueListening:
            continueListening()
        case let .recommendation(sourceID, recommendation):
            open(recommendation, from: sourceID)
        case let .recent(track):
            let rows = recent.map(TrackRow.init)
            play(rows, startingAt: rows.firstIndex { $0.track.id == track.id } ?? 0, title: "最近添加")
        }
    }

    private func play(_ rows: [TrackRow], startingAt index: Int, title: String) {
        let quality = context.preferences.streamingQuality
        context.player.play(
            rows.map { $0.queueItem(sources: sources, policy: nil, quality: quality) },
            startingAt: index,
            from: .init(title: title)
        )
    }

    private func continueListening() {
        let player = context.player
        if player.queue.current != nil {
            player.togglePlayPause()
            return
        }
        guard let lastPlay else { return }
        if let playlist = lastPlay.playlist {
            let store = context.store
            Task { [weak self] in
                guard let self else { return }
                let rows = await ((try? store.items(in: playlist.id)) ?? []).map(TrackRow.init)
                let start = rows.firstIndex { $0.track.id == lastPlay.track.id } ?? 0
                let quality = context.preferences.streamingQuality
                let items = rows.map { $0.queueItem(sources: self.sources, policy: playlist.sourcePolicy, quality: quality) }
                context.player.play(items, startingAt: start, from: .init(title: playlist.name, playlistID: playlist.id))
            }
        } else {
            play([TrackRow(lastPlay.track)], startingAt: 0, title: lastPlay.track.track.title)
        }
    }

    private func open(_ recommendation: Recommendation, from sourceID: Source.ID) {
        let context = context
        guard let provider = context.registry[sourceID] as? any RecommendationProviding else { return }
        if case .track = recommendation.kind {
            let shelf = shelves.first { $0.source.id == sourceID }?.items ?? []
            let songs = shelf.filter { $0.track != nil }
            let remote = songs.compactMap(\.track)
            let start = songs.firstIndex(of: recommendation) ?? 0
            Task { [weak self] in
                do {
                    let rows = try await RemoteTracks.rows(remote, from: sourceID, store: context.store)
                    self?.play(rows, startingAt: start, title: "每日推荐")
                } catch {
                    self?.presentError(error)
                }
            }
            return
        }
        let content = TrackListViewController.Content.remote(title: recommendation.title, load: {
            let tracks = try await provider.tracks(in: recommendation)
            return try await RemoteTracks.rows(tracks, from: sourceID, store: context.store)
        })
        let controller = TrackListViewController(content: content, context: context)
        navigationController?.pushViewController(controller, animated: true)
    }

    // MARK: Presenting

    private func presentSettings() {
        let settings = UINavigationController(rootViewController: SettingsViewController(context: context))
        present(settings, animated: true)
    }

    private func presentSetup(_ kind: SourceKind) {
        present(SourceSetup.makeSheet(for: kind, context: context), animated: true)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first, case let .recent(track) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let context = context
        let sources = sources
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            TrackMenu(row: TrackRow(track), context: context, sources: sources, playlist: nil, ownPlaylists: [], presenter: self).make()
        }
    }
}

extension Recommendation {
    /// The song, when this tile is a single song.
    var track: RemoteTrack? {
        guard case let .track(track) = kind else { return nil }
        return track
    }
}
#endif
