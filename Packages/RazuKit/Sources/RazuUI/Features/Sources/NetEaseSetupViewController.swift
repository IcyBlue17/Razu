#if os(iOS)
import Foundation
import RazuCore
import RazuNetEase
import UIKit

/// Connects NetEase Cloud Music: server address → live connection test → QR login (spec §5).
final class NetEaseSetupViewController: UITableViewController {
    private enum Probe {
        case idle
        case running
        case ok(NetEaseServerProbe.Result)
        case failed(String)
    }

    private enum Row {
        case address, test, probeResult, login, phoneLogin, account
    }

    private let context: AppContext
    private var source: Source?
    private var probe = Probe.idle
    private var account: String?
    private let addressCell = TextFieldCell(style: .default, reuseIdentifier: nil)
    private var probeTask: Task<Void, Never>?

    init(context: AppContext, source: Source?) {
        self.context = context
        self.source = source
        super.init(style: .insetGrouped)
        title = "网易云音乐"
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

        let field = addressCell.field
        field.placeholder = "例如 http://192.168.1.10:3000"
        field.keyboardType = .URL
        field.textContentType = .URL
        field.returnKeyType = .go
        field.accessibilityLabel = "服务器地址"
        if case let .netease(url) = source?.configuration {
            field.text = url.absoluteString
        }
        field.addAction(UIAction { [weak self] _ in self?.addressChanged() }, for: .editingChanged)
        field.addAction(UIAction { [weak self] _ in self?.runProbe() }, for: .editingDidEndOnExit)
        updateDoneButton()
        if serverURL != nil {
            runProbe()
        }
        if let source {
            loadAccount(for: source)
        }
    }

    /// Accepts "host:port" too and assumes http, which is how most home servers run.
    private var serverURL: URL? {
        guard var text = addressCell.field.text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = "http://" + text
        }
        guard let url = URL(string: text), let scheme = url.scheme, ["http", "https"].contains(scheme),
              url.host() != nil else { return nil }
        return url
    }

    private func addressChanged() {
        probeTask?.cancel()
        probe = .idle
        updateDoneButton()
        tableView.reloadData()
        restoreFocus()
    }

    private func restoreFocus() {
        if !addressCell.field.isFirstResponder {
            addressCell.field.becomeFirstResponder()
        }
    }

    private func updateDoneButton() {
        navigationItem.rightBarButtonItem?.isEnabled = serverURL != nil
    }

    // MARK: Table

    private var sections: [[Row]] {
        var sections: [[Row]] = [[.address]]
        switch probe {
        case .idle, .running: sections.append([.test])
        case .ok, .failed: sections.append([.test, .probeResult])
        }
        sections.append(account == nil ? [.login, .phoneLogin] : [.account, .login, .phoneLogin])
        return sections
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["服务器地址", "连接测试", "账号"][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            var text = "填写你自己部署的 NeteaseCloudMusicApi 地址。地址在家里的局域网时，系统会询问是否允许 Razu 访问「本地网络」，请选择允许。"
            if serverURL?.scheme == "http" {
                text += "\n\n这是 http 地址，登录 cookie 会以明文经过网络，只建议在家里的网络里使用。"
            }
            return text
        case 2:
            return "用网易云音乐 App 扫码即可登录。登录信息只保存在本机钥匙串里。"
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section][indexPath.row] {
        case .address:
            return addressCell
        case .test:
            if case .running = probe {
                let cell = UITableViewCell.action("正在测试…", enabled: false)
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
                return cell
            }
            return .action("测试连接", symbol: "bolt.horizontal", enabled: serverURL != nil)
        case .probeResult:
            switch probe {
            case let .ok(result):
                let ms = Int((result.latency / .milliseconds(1)).rounded())
                let value = ["延迟 \(ms) ms", result.version.map { "API \($0)" }].compactMap(\.self).joined(separator: " · ")
                return .value("可以连接", value, symbol: "checkmark.circle.fill", tint: .systemGreen)
            case let .failed(message):
                let cell = UITableViewCell()
                var content = UIListContentConfiguration.subtitleCell()
                content.text = "连不上这个地址"
                content.secondaryText = message
                content.secondaryTextProperties.color = .secondaryLabel
                content.image = UIImage(systemName: "xmark.octagon.fill")
                content.imageProperties.tintColor = .systemRed
                cell.contentConfiguration = content
                cell.selectionStyle = .none
                return cell
            default:
                return UITableViewCell()
            }
        case .account:
            return .value("已登录", account, symbol: "person.crop.circle.fill", tint: .systemGreen)
        case .login:
            let canLogin = serverURL != nil
            return .action(account == nil ? "扫码登录" : "扫码换一个账号", symbol: "qrcode.viewfinder", enabled: canLogin)
        case .phoneLogin:
            return .action("使用手机号登录", symbol: "iphone", enabled: serverURL != nil)
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch sections[indexPath.section][indexPath.row] {
        case .test: runProbe()
        case .login: startLogin(phone: false)
        case .phoneLogin: startLogin(phone: true)
        default: break
        }
    }

    // MARK: Actions

    /// A wrong LAN address should fail in seconds, not after the default minute.
    private static let probeSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        return URLSession(configuration: configuration)
    }()

    private func runProbe() {
        guard let url = serverURL else { return }
        probeTask?.cancel()
        probe = .running
        tableView.reloadSections([1], with: .none)
        let isDemo = context.isDemo
        probeTask = Task { [weak self] in
            let next: Probe
            do {
                if isDemo {
                    next = .ok(.init(latency: .milliseconds(23), version: "4.29.7"))
                } else {
                    next = try await .ok(NetEaseServerProbe(serverURL: url, transport: Self.probeSession).run())
                }
            } catch is CancellationError {
                return
            } catch {
                next = .failed(ErrorMessage.describe(error))
            }
            guard !Task.isCancelled, let self else { return }
            probe = next
            tableView.reloadData()
        }
    }

    /// Saves the source (creating it on first use) so the login can store its cookie.
    @discardableResult
    private func saveSource() async -> Source? {
        guard let url = serverURL else { return nil }
        let priority = await context.sources().count
        var source = source ?? Source(
            kind: .netease,
            displayName: SourceKind.netease.title,
            priority: priority,
            configuration: .netease(serverURL: url)
        )
        source.configuration = .netease(serverURL: url)
        do {
            try await context.store.save(source)
            self.source = source
            await context.sourcesDidChange()
            return source
        } catch {
            presentError(error)
            return nil
        }
    }

    private func startLogin(phone: Bool) {
        guard let url = serverURL else { return }
        Task {
            guard let source = await saveSource() else { return }
            let credentials = context.credentials
            let signedIn: (String?) -> Void = { [weak self] nickname in
                guard let self else { return }
                account = nickname ?? "网易云账号"
                tableView.reloadData()
                Task { await self.context.sourcesDidChange() }
            }
            let controller: UIViewController = if phone {
                NetEasePhoneLoginViewController(
                    login: NetEasePhoneLogin(source: source, serverURL: url, credentials: credentials, transport: URLSession.shared),
                    onSignedIn: signedIn
                )
            } else {
                NetEaseLoginViewController(
                    login: NetEaseQRLogin(source: source, serverURL: url, credentials: credentials, transport: URLSession.shared),
                    onSignedIn: signedIn
                )
            }
            navigationController?.pushViewController(controller, animated: true)
        }
    }

    private func loadAccount(for source: Source) {
        Task { [weak self] in
            guard let connector = self?.context.registry[source.id] else { return }
            if case let .connected(account) = await connector.connectionStatus() {
                self?.account = account ?? "网易云账号"
                self?.tableView.reloadData()
            }
        }
    }

    private func finish() {
        Task {
            if await saveSource() != nil {
                dismiss(animated: true)
            }
        }
    }
}
#endif
