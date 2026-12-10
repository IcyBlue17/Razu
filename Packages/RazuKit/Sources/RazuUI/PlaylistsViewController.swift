#if os(iOS)
import RazuCore
import UIKit

/// Placeholder: every playlist, mirrored and Razu-owned, in one list.
final class PlaylistsViewController: UICollectionViewController {
    private let context: AppContext
    private var dataSource: UICollectionViewDiffableDataSource<Int, Playlist>!
    private var observation: Task<Void, Never>?

    init(context: AppContext) {
        self.context = context
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .insetGrouped)))
        title = "资料库"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.createPlaylist() }),
            UIBarButtonItem(
                image: UIImage(systemName: "arrow.triangle.2.circlepath"),
                primaryAction: UIAction { [weak self] _ in self?.syncAll() }
            ),
        ]

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Playlist> { cell, _, playlist in
            var content = cell.defaultContentConfiguration()
            content.text = playlist.name
            content.secondaryText = playlist.kind == .mirrored ? "已同步" : "Razu 歌单"
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, playlist in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: playlist)
        }

        observation = Task { [weak self, store = context.store] in
            do {
                for try await playlists in store.observePlaylists() {
                    guard let self else { return }
                    apply(playlists)
                }
            } catch {}
        }
    }

    private func apply(_ playlists: [Playlist]) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, Playlist>()
        snapshot.appendSections([0])
        snapshot.appendItems(playlists)
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let playlist = dataSource.itemIdentifier(for: indexPath) else { return }
        navigationController?.pushViewController(PlaylistViewController(playlist: playlist, context: context), animated: true)
    }

    private func createPlaylist() {
        let alert = UIAlertController(title: "新建歌单", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "名称" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "创建", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text, !name.isEmpty else { return }
            Task { try? await self.context.store.createPlaylist(named: name) }
        })
        present(alert, animated: true)
    }

    private func syncAll() {
        Task {
            for case let provider as any PlaylistProviding in context.registry.all {
                do {
                    try await context.synchronizer.syncAll(from: provider)
                } catch {
                    presentError(error)
                }
            }
        }
    }
}

extension UIViewController {
    func presentError(_ error: any Error) {
        let alert = UIAlertController(title: "出错了", message: String(describing: error), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
#endif
