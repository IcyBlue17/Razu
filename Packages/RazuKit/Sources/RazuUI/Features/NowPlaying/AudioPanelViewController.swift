#if os(iOS)
import AVFoundation
import RazuCore
import UIKit

/// The "音频" segment: where the sound comes from and what happens to it on the way out.
///
/// Signal chain on top (source format → EQ → output device and sample rate). Apple Music
/// tracks play through the system player, so EQ is greyed out with the reason (spec §8).
final class AudioPanelViewController: UITableViewController {
    struct Model: Equatable {
        var sourceName: String
        var format: String
        var isSystemPlayback: Bool
    }

    private var model: Model?

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(routeChanged),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    /// Route changes arrive on a background queue.
    @objc private nonisolated func routeChanged() {
        Task { @MainActor in self.tableView.reloadData() }
    }

    func show(_ model: Model?) {
        guard model != self.model else { return }
        self.model = model
        if isViewLoaded {
            tableView.reloadData()
        }
    }

    private var output: (name: String, detail: String) {
        let session = AVAudioSession.sharedInstance()
        let port = session.currentRoute.outputs.first
        let rate = session.sampleRate > 0 ? String(format: "%.1f kHz", session.sampleRate / 1000) : ""
        return (port?.portName ?? "iPhone 扬声器", rate)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 3 : 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "信号链" : "均衡器"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        if model?.isSystemPlayback == true {
            return "Apple Music 的歌由系统播放，Razu 拿不到音频数据，所以均衡器对这首歌不生效。"
        }
        return "每个耳机会记住自己的均衡器设置。"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let system = model?.isSystemPlayback == true
        if indexPath.section == 1 {
            let cell = UITableViewCell.value("均衡器", system ? "不适用" : "关闭", symbol: "slider.vertical.3")
            cell.contentView.alpha = system ? 0.4 : 1
            return cell
        }
        switch indexPath.row {
        case 0: return .value(model?.sourceName ?? "来源", model?.format ?? "—", symbol: "waveform")
        case 1: return .value("均衡器", system ? "系统播放，跳过" : "直通", symbol: "slider.vertical.3")
        default: return .value(output.name, output.detail, symbol: "headphones")
        }
    }
}
#endif
