#if os(iOS)
import Foundation
import RazuCore

/// User settings that aren't library data. Backed by `UserDefaults`.
@MainActor
public final class AppPreferences {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.streamingQuality: QualityPreference.best.rawValue,
            Key.cellularQuality: QualityPreference.balanced.rawValue,
            Key.autoSwitchSource: true,
            Key.headphonePrompt: true,
            Key.rememberDeviceEQ: true,
            Key.coverTint: 1.0,
            Key.gapless: true,
            Key.replayGain: false,
        ])
    }

    private enum Key {
        static let recentSearches = "recentSearches"
        static let streamingQuality = "streamingQuality"
        static let cellularQuality = "cellularQuality"
        static let autoSwitchSource = "autoSwitchSource"
        static let headphonePrompt = "headphonePrompt"
        static let rememberDeviceEQ = "rememberDeviceEQ"
        static let coverTint = "coverTint"
        static let lyricsLarge = "lyricsLarge"
        static let gapless = "gapless"
        static let replayGain = "replayGain"
    }

    public var recentSearches: [String] {
        get { defaults.stringArray(forKey: Key.recentSearches) ?? [] }
        set { defaults.set(Array(newValue.prefix(12)), forKey: Key.recentSearches) }
    }

    public func rememberSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        recentSearches = [trimmed] + recentSearches.filter { $0 != trimmed }
    }

    public var streamingQuality: QualityPreference {
        get { QualityPreference(rawValue: defaults.string(forKey: Key.streamingQuality) ?? "") ?? .best }
        set { defaults.set(newValue.rawValue, forKey: Key.streamingQuality) }
    }

    public var cellularQuality: QualityPreference {
        get { QualityPreference(rawValue: defaults.string(forKey: Key.cellularQuality) ?? "") ?? .balanced }
        set { defaults.set(newValue.rawValue, forKey: Key.cellularQuality) }
    }

    public var autoSwitchSource: Bool {
        get { defaults.bool(forKey: Key.autoSwitchSource) }
        set { defaults.set(newValue, forKey: Key.autoSwitchSource) }
    }

    public var headphonePrompt: Bool {
        get { defaults.bool(forKey: Key.headphonePrompt) }
        set { defaults.set(newValue, forKey: Key.headphonePrompt) }
    }

    public var rememberDeviceEQ: Bool {
        get { defaults.bool(forKey: Key.rememberDeviceEQ) }
        set { defaults.set(newValue, forKey: Key.rememberDeviceEQ) }
    }

    /// 0…1, how strongly cover colours tint Now Playing.
    public var coverTint: Double {
        get { defaults.double(forKey: Key.coverTint) }
        set { defaults.set(newValue, forKey: Key.coverTint) }
    }

    public var lyricsLarge: Bool {
        get { defaults.bool(forKey: Key.lyricsLarge) }
        set { defaults.set(newValue, forKey: Key.lyricsLarge) }
    }

    public var gapless: Bool {
        get { defaults.bool(forKey: Key.gapless) }
        set { defaults.set(newValue, forKey: Key.gapless) }
    }

    public var replayGain: Bool {
        get { defaults.bool(forKey: Key.replayGain) }
        set { defaults.set(newValue, forKey: Key.replayGain) }
    }
}

extension QualityPreference {
    var title: String {
        switch self {
        case .best: "最高"
        case .balanced: "高"
        case .dataSaver: "省流量"
        }
    }
}
#endif
