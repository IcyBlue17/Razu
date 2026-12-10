#if os(iOS)
import RazuCore
import RazuLibrary
import UIKit

/// Placeholder: a playlist's songs, which source each would play from, and a menu
/// to pin a specific source per song.
final class PlaylistViewController: UICollectionViewController {
    private let playlist: Playlist
    private let context: AppContext
    private var items: [PlaylistItem] = []
    private var sources: [Source.ID: Source] = [:]
    private var dataSource: UICollectionViewDiffableDataSource<Int, PlaylistEntry.ID>!
    private var observation: Task<Void, Never>?

    init(playlist: Playlist, context: AppContext) {
        self.playlist = playlist
        self.context = context
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .plain)))
        title = playlist.name
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, PlaylistEntry.ID> { [weak self] cell, _, id in
            guard let self, let item = items.first(where: { $0.id == id }) else { return }
            var content = cell.defaultContentConfiguration()
            content.text = item.track.title
            content.secondaryText = "\(item.track.artist) · \(sourceSummary(for: item))"
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }

        observation = Task { [weak self, store = context.store, id = playlist.id] in
            let sources = await (try? store.sources()) ?? []
            self?.sources = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
            do {
                for try await items in store.observeItems(in: id) {
                    guard let self else { return }
                    apply(items)
                }
            } catch {}
        }
    }

    private func apply(_ items: [PlaylistItem]) {
        self.items = items
        var snapshot = NSDiffableDataSourceSnapshot<Int, PlaylistEntry.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(items.map(\.id))
        let visible = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(items.map(\.id).filter(visible.contains))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func candidates(for item: PlaylistItem) -> [TrackVariant] {
        VariantResolver().candidates(
            for: item.variants,
            pinned: item.entry.pinnedVariantID,
            in: .init(sources: Array(sources.values), policy: playlist.sourcePolicy, quality: context.player.quality)
        )
    }

    private func sourceSummary(for item: PlaylistItem) -> String {
        guard let first = candidates(for: item).first else { return "无可用来源" }
        let name = sources[first.sourceID]?.displayName ?? "?"
        return item.entry.pinnedVariantID == nil ? "自动：\(name)" : "指定：\(name)"
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let queue = items.map { QueueItem(track: $0.track, candidates: candidates(for: $0)) }
        context.player.play(queue, startingAt: indexPath.item)
        collectionView.deselectItem(at: indexPath, animated: true)
    }

    override func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first else { return nil }
        let item = items[indexPath.item]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            guard let self else { return nil }
            let automatic = UIAction(title: "自动选择", state: item.entry.pinnedVariantID == nil ? .on : .off) { _ in
                Task { try? await self.context.store.pin(nil, for: item.entry.id) }
            }
            let pins = item.variants.map { variant in
                UIAction(
                    title: self.sources[variant.sourceID]?.displayName ?? variant.sourceID.rawValue,
                    subtitle: variant.quality.map { "\($0.tier)" },
                    state: item.entry.pinnedVariantID == variant.id ? .on : .off
                ) { _ in
                    Task { try? await self.context.store.pin(variant.id, for: item.entry.id) }
                }
            }
            return UIMenu(children: [
                UIMenu(title: "播放来源", options: .displayInline, children: [automatic] + pins),
            ])
        })
    }
}
#endif
