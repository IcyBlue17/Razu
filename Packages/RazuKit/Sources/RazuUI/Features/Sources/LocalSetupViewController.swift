#if os(iOS)
import RazuCore
import RazuLocal
import UIKit
import UniformTypeIdentifiers

/// Local files: import from the Files app, or drop songs into Razu's shared folder.
final class LocalSetupViewController: UITableViewController, UIDocumentPickerDelegate {
    private let context: AppContext
    private var source: Source?
    private var importedCount: Int?

    init(context: AppContext, source: Source?) {
        self.context = context
        self.source = source
        super.init(style: .insetGrouped)
        title = "本机文件"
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
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        importedCount == nil ? 2 : 3
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "支持 FLAC、ALAC、MP3、AAC。也可以在「文件」App 里打开「我的 iPhone › Razu」，把歌直接拖进去，或用电脑上的「访达」共享文件。"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch indexPath.row {
        case 0: .action("从「文件」导入…", symbol: "folder")
        case 1: .action("重新扫描 Razu 文件夹", symbol: "arrow.clockwise")
        default: .value("已加入资料库", "\(importedCount ?? 0) 首", symbol: "checkmark.circle.fill", tint: .systemGreen)
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.row {
        case 0:
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
            picker.allowsMultipleSelection = true
            picker.delegate = self
            present(picker, animated: true)
        case 1:
            Task { await scan() }
        default:
            break
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Task {
            guard let local = await localSource() else { return }
            let fileManager = FileManager.default
            for url in urls {
                let destination = local.root.appendingPathComponent(url.lastPathComponent)
                try? fileManager.removeItem(at: destination)
                do {
                    try fileManager.moveItem(at: url, to: destination)
                } catch {
                    presentError(error)
                }
            }
            await scan()
        }
    }

    /// Saves the source on first use and returns its live connector.
    private func localSource() async -> LocalSource? {
        if source == nil {
            let new = await Source(
                kind: .local,
                displayName: SourceKind.local.title,
                priority: context.sources().count,
                configuration: .local
            )
            do {
                try await context.store.save(new)
                source = new
                await context.sourcesDidChange()
            } catch {
                presentError(error)
                return nil
            }
        }
        guard let source else { return nil }
        return context.registry[source.id] as? LocalSource
    }

    private func scan() async {
        guard let local = await localSource(), let source else { return }
        do {
            let tracks = try await local.scan()
            for track in tracks {
                try await context.store.ingest(track, from: source.id)
            }
            importedCount = tracks.count
            tableView.reloadData()
            NotificationCenter.default.post(name: .razuSourcesDidChange, object: nil)
        } catch {
            presentError(error)
        }
    }

    private func finish() {
        Task {
            _ = await localSource()
            dismiss(animated: true)
        }
    }
}

/// Builds the setup sheet for a kind of source: a plain sheet with Cancel / Done (spec §5).
@MainActor
enum SourceSetup {
    static func makeController(for kind: SourceKind, context: AppContext, source: Source? = nil) -> UIViewController {
        switch kind {
        case .netease: NetEaseSetupViewController(context: context, source: source)
        case .appleMusic: AppleMusicSetupViewController(context: context, source: source)
        case .local: LocalSetupViewController(context: context, source: source)
        }
    }

    static func makeSheet(for kind: SourceKind, context: AppContext, source: Source? = nil) -> UIViewController {
        let navigation = UINavigationController(rootViewController: makeController(for: kind, context: context, source: source))
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }
}
#endif
