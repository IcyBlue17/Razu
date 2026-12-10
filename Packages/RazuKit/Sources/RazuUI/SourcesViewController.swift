#if os(iOS)
import RazuAppleMusic
import RazuCore
import RazuNetEase
import UIKit

/// Placeholder: add sources, sign in, and set the global priority (top plays first).
final class SourcesViewController: UITableViewController {
    private let context: AppContext
    private var sources: [Source] = []
    private var statuses: [Source.ID: ConnectionStatus] = [:]

    init(context: AppContext) {
        self.context = context
        super.init(style: .insetGrouped)
        title = "来源"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .add, menu: UIMenu(children: [
            UIAction(title: "网易云音乐（自建 API）") { [weak self] _ in self?.addNetEase() },
            UIAction(title: "Apple Music") { [weak self] _ in self?.addSource(
                .appleMusic,
                name: "Apple Music",
                configuration: .appleMusic(storefront: nil)
            ) },
            UIAction(title: "本地音乐") { [weak self] _ in self?.addSource(.local, name: "本地音乐", configuration: .local) },
        ]))
        navigationItem.leftBarButtonItem = editButtonItem
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await reload() }
    }

    private func reload() async {
        sources = await (try? context.store.sources()) ?? []
        tableView.reloadData()
        for source in sources {
            statuses[source.id] = await context.registry[source.id]?.connectionStatus()
        }
        tableView.reloadData()
    }

    // MARK: Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sources.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let source = sources[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = source.displayName
        content.secondaryText = statuses[source.id].map(describe) ?? "检查中…"
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        let moved = sources.remove(at: from.row)
        sources.insert(moved, at: to.row)
        let order = sources.map(\.id)
        Task { try? await context.store.reorderSources(order) }
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        let id = sources[indexPath.row].id
        Task {
            try? await context.store.deleteSource(id)
            await context.reloadSources()
            await reload()
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let source = sources[indexPath.row]
        switch source.configuration {
        case let .netease(serverURL):
            let login = NetEaseQRLogin(source: source, serverURL: serverURL, credentials: context.credentials, transport: URLSession.shared)
            let controller = NetEaseLoginViewController(login: login) { [weak self] in
                Task { await self?.reload() }
            }
            present(UINavigationController(rootViewController: controller), animated: true)
        case .appleMusic:
            askForMediaUserToken(source)
        case .local:
            break
        }
    }

    // MARK: Adding

    private func addNetEase() {
        let alert = UIAlertController(title: "网易云音乐", message: "填写你部署的 NeteaseCloudMusicApi 地址", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://music-api.example.com"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "添加", style: .default) { [weak self, weak alert] _ in
            guard let text = alert?.textFields?.first?.text, let url = URL(string: text), url.scheme != nil else { return }
            self?.addSource(.netease, name: "网易云音乐", configuration: .netease(serverURL: url))
        })
        present(alert, animated: true)
    }

    private func addSource(_ kind: SourceKind, name: String, configuration: SourceConfiguration) {
        let source = Source(kind: kind, displayName: name, priority: sources.count, configuration: configuration)
        Task {
            try? await context.store.save(source)
            await context.reloadSources()
            await reload()
        }
    }

    /// Lyrics and motion artwork need the web player's `media-user-token` (personal use only).
    private func askForMediaUserToken(_ source: Source) {
        let alert = UIAlertController(
            title: "Apple Music 歌词",
            message: "粘贴 music.apple.com 的 media-user-token，用于逐字歌词和动态封面",
            preferredStyle: .alert
        )
        alert.addTextField { $0.placeholder = "media-user-token" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self, let token = alert?.textFields?.first?.text, !token.isEmpty else { return }
            Task {
                do {
                    try self.context.credentials.setSecret(token, for: CredentialKey.appleMusicMediaUserToken(source.id))
                    let developerToken = try await WebPlayerToken(transport: URLSession.shared).fetch()
                    try self.context.credentials.setSecret(developerToken, for: CredentialKey.appleMusicDeveloperToken(source.id))
                } catch {
                    self.presentError(error)
                }
            }
        })
        present(alert, animated: true)
    }

    private func describe(_ status: ConnectionStatus) -> String {
        switch status {
        case let .connected(account): account.map { "已连接：\($0)" } ?? "已连接"
        case .signedOut: "未登录"
        case let .unreachable(reason): "无法连接：\(reason)"
        }
    }
}
#endif
