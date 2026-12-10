#if os(iOS)
import RazuCore
import UIKit

/// Placeholder Home. With no sources yet it shows the spec's "browse first, connect later"
/// cards; each opens the source settings. Settings live behind the avatar button.
final class HomeViewController: UICollectionViewController {
    private enum Item: Hashable {
        case connect(SourceKind)
        case continueListening
    }

    private let context: AppContext
    private var dataSource: UICollectionViewDiffableDataSource<Int, Item>!

    init(context: AppContext) {
        self.context = context
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .insetGrouped)))
        title = "首页"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "person.crop.circle"),
            primaryAction: UIAction { [weak self] _ in self?.showSettings() }
        )

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, item in
            var content = cell.defaultContentConfiguration()
            switch item {
            case .connect(.netease): content.text = "连接网易云音乐"
            case .connect(.appleMusic): content.text = "连接 Apple Music"
            case .connect(.local): content.text = "导入本机文件"
            case .continueListening: content.text = "继续播放"
            }
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: item)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task {
            let connected = await Set(((try? context.store.sources()) ?? []).map(\.kind))
            var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
            snapshot.appendSections([0])
            snapshot.appendItems(connected.isEmpty ? [] : [.continueListening])
            snapshot.appendItems(SourceKind.allCases.filter { !connected.contains($0) }.map(Item.connect))
            await dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        if case .connect = dataSource.itemIdentifier(for: indexPath) {
            showSettings()
        }
    }

    private func showSettings() {
        let settings = UINavigationController(rootViewController: SourcesViewController(context: context))
        present(settings, animated: true)
    }
}
#endif
