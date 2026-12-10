#if os(iOS)
import Foundation
import MusicKit
import RazuAppleMusic
import RazuCore
import UIKit

/// Connects Apple Music: the system authorization, plus an optional web token that
/// unlocks word-timed lyrics and motion artwork (spec §5).
final class AppleMusicSetupViewController: UITableViewController {
    private let context: AppContext
    private var source: Source?
    private var status = MusicAuthorization.currentStatus
    private let tokenCell = TextFieldCell(style: .default, reuseIdentifier: nil)
    private var hasSavedToken = false

    init(context: AppContext, source: Source?) {
        self.context = context
        self.source = source
        super.init(style: .insetGrouped)
        title = "Apple Music"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.finish()
        })
        let field = tokenCell.field
        field.isSecureTextEntry = true
        field.accessibilityLabel = "media-user-token"
        if let source, (try? context.credentials.secret(for: CredentialKey.appleMusicMediaUserToken(source.id))) != nil {
            hasSavedToken = true
            field.placeholder = "已保存，粘贴新的可替换"
        } else {
            field.placeholder = "粘贴 media-user-token"
        }
    }

    // MARK: Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? (status == .authorized ? 1 : 2) : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "资料库访问" : "可选：逐字歌词与动态封面"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "需要 Apple Music 订阅。Apple Music 的歌由系统播放，所以均衡器不会作用在这些歌上。"
        }
        return "在电脑浏览器登录 music.apple.com，打开开发者工具，在 Cookie 里找到 media-user-token，复制它的值粘贴到这里。它只保存在本机钥匙串里，过期后 Razu 会提醒你更新。"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 1 {
            return tokenCell
        }
        if indexPath.row == 1 {
            return .action(status == .denied ? "在「设置」里允许访问" : "允许访问 Apple Music", symbol: "music.note")
        }
        switch status {
        case .authorized: return .value("状态", "已授权", symbol: "checkmark.circle.fill", tint: .systemGreen)
        case .denied: return .value("状态", "已拒绝", symbol: "xmark.circle.fill", tint: .systemRed)
        case .restricted: return .value("状态", "受限制", symbol: "lock.fill", tint: .secondaryLabel)
        default: return .value("状态", "未授权", symbol: "circle.dashed", tint: .secondaryLabel)
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath == IndexPath(row: 1, section: 0) else { return }
        if status == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
            return
        }
        Task {
            status = await MusicAuthorization.request()
            tableView.reloadSections([0], with: .automatic)
        }
    }

    // MARK: Saving

    private func finish() {
        let token = tokenCell.field.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        Task {
            let priority = await context.sources().count
            var source = source ?? Source(
                kind: .appleMusic,
                displayName: SourceKind.appleMusic.title,
                priority: priority,
                configuration: .appleMusic(storefront: nil)
            )
            source.isEnabled = true
            do {
                try await context.store.save(source)
                self.source = source
                if !token.isEmpty {
                    try await saveTokens(token, for: source)
                }
                await context.sourcesDidChange()
                dismiss(animated: true)
            } catch {
                presentError(error)
            }
        }
    }

    /// The web player's developer token rides along with the user token for amp-api calls.
    private func saveTokens(_ mediaUserToken: String, for source: Source) async throws {
        try context.credentials.setSecret(mediaUserToken, for: CredentialKey.appleMusicMediaUserToken(source.id))
        let developerToken = try await WebPlayerToken(transport: URLSession.shared).fetch()
        try context.credentials.setSecret(developerToken, for: CredentialKey.appleMusicDeveloperToken(source.id))
    }
}
#endif
