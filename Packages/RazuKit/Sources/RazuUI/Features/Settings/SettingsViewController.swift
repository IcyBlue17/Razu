#if os(iOS)
import Nuke
import RazuCore
import UIKit

/// Settings, opened from the avatar on Home. Inset grouped, system look (spec §8).
final class SettingsViewController: UITableViewController {
    private struct Row {
        var cell: () -> UITableViewCell
        var select: (() -> Void)?
    }

    private struct Section {
        var header: String?
        var footer: String?
        var rows: [Row]
    }

    private let context: AppContext
    private var sources: [Source] = []
    private var statuses: [Source.ID: ConnectionStatus] = [:]
    private var sections: [Section] = []

    init(context: AppContext) {
        self.context = context
        super.init(style: .insetGrouped)
        title = "设置"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        NotificationCenter.default.addObserver(self, selector: #selector(sourcesChanged), name: .razuSourcesDidChange, object: nil)
        rebuild()
        loadSources()
    }

    @objc private func sourcesChanged() {
        loadSources()
    }

    private func loadSources() {
        let context = context
        Task { [weak self] in
            let sources = await context.sources()
            self?.sources = sources
            self?.rebuild()
            // Checked in parallel: an unreachable server shouldn't hold up the others.
            await withTaskGroup(of: (Source.ID, ConnectionStatus?).self) { group in
                for source in sources {
                    let connector = context.registry[source.id]
                    group.addTask { await (source.id, connector?.connectionStatus()) }
                }
                for await (id, status) in group {
                    self?.statuses[id] = status
                    self?.rebuild()
                }
            }
        }
    }

    private func rebuild() {
        sections = [
            sourcesSection(), playbackSection(), headphonesSection(), appearanceSection(), extrasSection(), cacheSection(), aboutSection(),
        ]
        tableView.reloadData()
    }

    // MARK: Sections

    private func sourcesSection() -> Section {
        var rows = sources.map { source in
            Row(cell: { [weak self] in self?.sourceCell(source) ?? UITableViewCell() }, select: { [weak self] in
                guard let self else { return }
                present(SourceSetup.makeSheet(for: source.kind, context: context, source: source), animated: true)
            })
        }
        let missing = SourceKind.allCases.filter { kind in !sources.contains { $0.kind == kind } }
        if !missing.isEmpty {
            rows.append(Row(cell: { [weak self] in
                let cell = UITableViewCell.action("添加来源", symbol: "plus.circle")
                let button = UIButton(type: .system)
                button.showsMenuAsPrimaryAction = true
                button.menu = UIMenu(children: missing.map { kind in
                    UIAction(title: kind.title, image: UIImage(systemName: kind.symbolName)) { [weak self] _ in
                        guard let self else { return }
                        present(SourceSetup.makeSheet(for: kind, context: context), animated: true)
                    }
                })
                button.frame = cell.contentView.bounds
                button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                button.accessibilityLabel = "添加来源"
                cell.contentView.addSubview(button)
                return cell
            }))
        }
        if sources.count > 1 {
            let order = sources.map { $0.kind == .netease ? "网易云" : $0.displayName }.joined(separator: " › ")
            rows.append(Row(cell: {
                let cell = UITableViewCell.value("来源优先级", order)
                cell.accessoryType = .disclosureIndicator
                cell.selectionStyle = .default
                return cell
            }, select: { [weak self] in
                guard let self else { return }
                navigationController?.pushViewController(SourcePriorityViewController(context: context), animated: true)
            }))
        }
        return Section(
            header: "音乐来源",
            footer: "同一首歌在多个来源都有时，按优先级挑第一个能放的版本。",
            rows: rows
        )
    }

    private func sourceCell(_ source: Source) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.subtitleCell()
        content.text = source.displayName
        content.image = UIImage(systemName: source.kind.symbolName)
        content.secondaryTextProperties.color = .secondaryLabel
        switch statuses[source.id] {
        case nil: content.secondaryText = "正在检查…"
        case let .connected(account): content.secondaryText = account.map { "已连接 · \($0)" } ?? "已连接"
        case .signedOut: content.secondaryText = "未登录"
        case .unreachable: content.secondaryText = "连不上"
        }
        if case .unreachable = statuses[source.id] {
            content.secondaryTextProperties.color = .systemRed
        }
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    private func playbackSection() -> Section {
        let preferences = context.preferences
        let player = context.player
        return Section(header: "播放与音质", footer: "某个来源没有版权或放不了时，自动换到下一个有这首歌的来源。", rows: [
            Row(cell: {
                .menu("流媒体音质", options: QualityPreference.allCases, selected: preferences.streamingQuality, title: \.title) {
                    preferences.streamingQuality = $0
                    player.quality = $0
                }
            }),
            Row(cell: {
                .menu("蜂窝网络音质", options: QualityPreference.allCases, selected: preferences.cellularQuality, title: \.title) {
                    preferences.cellularQuality = $0
                }
            }),
            Row(cell: {
                .toggle("无版权时自动换来源", isOn: preferences.autoSwitchSource) { preferences.autoSwitchSource = $0 }
            }),
        ])
    }

    private func headphonesSection() -> Section {
        let preferences = context.preferences
        return Section(header: "耳机与均衡器", footer: "每个耳机记住自己的均衡器设置，接上时自动切换。", rows: [
            Row(cell: { .toggle("按设备记住均衡器", isOn: preferences.rememberDeviceEQ) { preferences.rememberDeviceEQ = $0 } }),
            Row(cell: { .toggle("接上耳机时提示", isOn: preferences.headphonePrompt) { preferences.headphonePrompt = $0 } }),
        ])
    }

    private func appearanceSection() -> Section {
        let preferences = context.preferences
        let strengths: [(String, Double)] = [("关闭", 0), ("柔和", 0.6), ("标准", 1)]
        let current = strengths.min { abs($0.1 - preferences.coverTint) < abs($1.1 - preferences.coverTint) }?.1 ?? 1
        return Section(header: "外观", footer: nil, rows: [
            Row(cell: {
                .menu("封面取色", options: strengths.map(\.1), selected: current, title: { value in
                    strengths.first { $0.1 == value }?.0 ?? ""
                }) { preferences.coverTint = $0 }
            }),
            Row(cell: { .toggle("大字号歌词", isOn: preferences.lyricsLarge) { preferences.lyricsLarge = $0 } }),
        ])
    }

    private func extrasSection() -> Section {
        let preferences = context.preferences
        let timer = context.sleepTimer
        let options: [SleepTimer.Option] = [.off, .minutes(15), .minutes(30), .minutes(60), .endOfTrack]
        return Section(header: "播放", footer: "音量均衡读取歌曲里的 ReplayGain 信息，让不同专辑听起来一样响。", rows: [
            Row(cell: {
                .menu("定时关闭", options: options, selected: timer.option, title: \.title) { timer.set($0) }
            }),
            Row(cell: { .toggle("音量均衡", isOn: preferences.replayGain) { preferences.replayGain = $0 } }),
            Row(cell: { .toggle("无缝播放", isOn: preferences.gapless) { preferences.gapless = $0 } }),
        ])
    }

    private func cacheSection() -> Section {
        let bytes = DataLoader.sharedUrlCache.currentDiskUsage + DataLoader.sharedUrlCache.currentMemoryUsage
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return Section(header: "缓存", footer: "封面图片会缓存在本机，清除后需要时会重新下载。", rows: [
            Row(cell: {
                let cell = UITableViewCell.value("清除封面缓存", size, symbol: "photo.stack")
                cell.selectionStyle = .default
                return cell
            }, select: { [weak self] in self?.confirmClearCache(size: size) }),
        ])
    }

    private func confirmClearCache(size: String) {
        let alert = UIAlertController(title: "清除封面缓存？", message: "将释放约 \(size)。", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "清除", style: .destructive) { [weak self] _ in
            ImagePipeline.shared.cache.removeAll()
            DataLoader.sharedUrlCache.removeAllCachedResponses()
            self?.rebuild()
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func aboutSection() -> Section {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "开发版"
        return Section(header: "关于", footer: "Razu 只供个人使用。", rows: [
            Row(cell: { .value("版本", version) }),
            Row(cell: { .action("源代码", symbol: "chevron.left.forwardslash.chevron.right") }, select: {
                if let url = URL(string: "https://github.com/IcyBlue17/Razu") {
                    UIApplication.shared.open(url)
                }
            }),
        ])
    }

    // MARK: Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].header
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        sections[section].footer
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        sections[indexPath.section].rows[indexPath.row].cell()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].rows[indexPath.row].select?()
    }
}

extension UITableViewCell {
    /// A row whose value is a pop-up menu of `options`, like the system's own settings.
    static func menu<Option: Equatable>(
        _ title: String,
        options: [Option],
        selected: Option,
        title optionTitle: @escaping (Option) -> String,
        onSelect: @escaping (Option) -> Void
    ) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.cell()
        content.text = title
        cell.contentConfiguration = content
        cell.selectionStyle = .none

        var configuration = UIButton.Configuration.plain()
        configuration.indicator = .popup
        configuration.contentInsets = .zero
        let button = UIButton(configuration: configuration)
        button.showsMenuAsPrimaryAction = true
        button.changesSelectionAsPrimaryAction = true
        button.menu = UIMenu(children: options.map { option in
            UIAction(title: optionTitle(option), state: option == selected ? .on : .off) { _ in onSelect(option) }
        })
        button.tintColor = .secondaryLabel
        button.sizeToFit()
        button.accessibilityLabel = title
        cell.accessoryView = button
        return cell
    }
}

/// Drag to set which source plays first when a song exists in several.
final class SourcePriorityViewController: UITableViewController {
    private let context: AppContext
    private var sources: [Source] = []

    init(context: AppContext) {
        self.context = context
        super.init(style: .insetGrouped)
        title = "来源优先级"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.isEditing = true
        Task {
            sources = await context.sources()
            tableView.reloadData()
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sources.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "拖动排序，排在上面的先放。单个歌单可以在歌单菜单里单独设置。"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = UIListContentConfiguration.cell()
        content.text = sources[indexPath.row].displayName
        content.image = UIImage(systemName: sources[indexPath.row].kind.symbolName)
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        false
    }

    override func tableView(_ tableView: UITableView, moveRowAt from: IndexPath, to: IndexPath) {
        let moved = sources.remove(at: from.row)
        sources.insert(moved, at: to.row)
        let order = sources.map(\.id)
        let context = context
        Task {
            try? await context.store.reorderSources(order)
            await context.sourcesDidChange()
        }
    }
}
extension SettingsViewController {
    /// Settings as a page sheet with a grabber, the same from Home and from the screenshot hook.
    static func makeSheet(context: AppContext) -> UIViewController {
        let navigation = UINavigationController(rootViewController: SettingsViewController(context: context))
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }
}
#endif
