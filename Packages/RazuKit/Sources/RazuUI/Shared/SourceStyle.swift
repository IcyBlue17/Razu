#if os(iOS)
import RazuCore
import UIKit

/// How each kind of source is named and drawn.
extension SourceKind {
    var title: String {
        switch self {
        case .netease: "网易云音乐"
        case .appleMusic: "Apple Music"
        case .local: "本机文件"
        }
    }

    var symbolName: String {
        switch self {
        case .netease: "cloud"
        case .appleMusic: "music.note"
        case .local: "iphone"
        }
    }

    /// Apple Music keeps its own pink; the others use the app tint.
    var symbolTint: UIColor {
        self == .appleMusic ? .systemPink : .tintColor
    }

    var connectPrompt: String {
        switch self {
        case .netease: "连接网易云音乐"
        case .appleMusic: "连接 Apple Music"
        case .local: "导入本机文件"
        }
    }

    var connectDetail: String {
        switch self {
        case .netease: "通过你自己部署的 API 服务器"
        case .appleMusic: "需要 Apple Music 订阅"
        case .local: "FLAC、ALAC、MP3、AAC"
        }
    }
}

extension TimeInterval {
    /// "3:41" style, with monospaced-friendly digits.
    var clockText: String {
        guard isFinite, self >= 0 else { return "--:--" }
        let total = Int(rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
#endif
