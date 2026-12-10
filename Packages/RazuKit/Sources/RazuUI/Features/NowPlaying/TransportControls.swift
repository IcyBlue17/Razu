#if os(iOS)
import AVKit
import RazuPlayback
import UIKit

/// The scrubber with elapsed and remaining time underneath.
final class ProgressControl: UIControl {
    private let slider = UISlider()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private(set) var isScrubbing = false
    /// The position the user let go at, in seconds.
    private(set) var scrubbedTime: TimeInterval = 0
    private var duration: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A thin bar at rest; the knob appears only while dragging.
        slider.setThumbImage(Self.thumb(diameter: 3), for: .normal)
        slider.setThumbImage(Self.thumb(diameter: 18), for: .highlighted)
        slider.addAction(UIAction { [weak self] _ in self?.scrubbing() }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] _ in self?.endScrub() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.accessibilityLabel = "播放进度"

        for label in [elapsedLabel, remainingLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .medium)
            label.textColor = UIColor.white.withAlphaComponent(0.6)
            label.isAccessibilityElement = false
        }
        remainingLabel.textAlignment = .right
        let times = UIStackView(arrangedSubviews: [elapsedLabel, remainingLabel])
        times.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [slider, times])
        stack.axis = .vertical
        stack.spacing = 2
        addSubview(stack)
        stack.pinEdges(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setTint(_ color: UIColor) {
        slider.minimumTrackTintColor = color
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.2)
        slider.thumbTintColor = color
    }

    func update(elapsed: TimeInterval, duration: TimeInterval?) {
        guard !isScrubbing else { return }
        self.duration = max(duration ?? 0, 0)
        slider.maximumValue = Float(max(self.duration, 1))
        slider.value = Float(min(elapsed, self.duration))
        showTimes(elapsed: elapsed)
    }

    private func showTimes(elapsed: TimeInterval) {
        elapsedLabel.text = elapsed.clockText
        remainingLabel.text = duration > 0 ? "-" + max(duration - elapsed, 0).clockText : "--:--"
        slider.accessibilityValue = "\(elapsed.clockText)，共 \(duration.clockText)"
    }

    private func scrubbing() {
        isScrubbing = true
        showTimes(elapsed: TimeInterval(slider.value))
        // VoiceOver adjusts the value without any touches, so commit right away.
        if !slider.isTracking {
            endScrub()
        }
    }

    private func endScrub() {
        scrubbedTime = TimeInterval(slider.value)
        isScrubbing = false
        sendActions(for: .valueChanged)
    }

    private static func thumb(diameter: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter)).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        }.withRenderingMode(.alwaysTemplate)
    }
}

/// Previous, play/pause and next, sized like the system player.
final class TransportView: UIStackView {
    private let player: PlayerController
    private let playButton = UIButton(type: .system)

    init(player: PlayerController) {
        self.player = player
        super.init(frame: .zero)
        let previous = Self.button(symbol: "backward.fill", size: 28, label: "上一首") { player.previous() }
        let next = Self.button(symbol: "forward.fill", size: 28, label: "下一首") { player.next() }
        playButton.configuration = Self.configuration(symbol: "play.fill", size: 40)
        playButton.addAction(UIAction { _ in player.togglePlayPause() }, for: .primaryActionTriggered)
        for view in [previous, playButton, next] {
            addArrangedSubview(view)
        }
        distribution = .equalCentering
        alignment = .center
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func update() {
        let isPlaying = player.state == .playing || player.state == .loading
        playButton.configuration = Self.configuration(symbol: isPlaying ? "pause.fill" : "play.fill", size: 40)
        playButton.accessibilityLabel = isPlaying ? "暂停" : "播放"
    }

    private static func configuration(symbol: String, size: CGFloat) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: size, weight: .regular)
        configuration.baseForegroundColor = .white
        configuration.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 16)
        return configuration
    }

    private static func button(symbol: String, size: CGFloat, label: String, action: @escaping @MainActor () -> Void) -> UIButton {
        let button = UIButton(configuration: configuration(symbol: symbol, size: size), primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label
        return button
    }
}

/// The bottom row in cover mode: lyrics, output device (system route picker), queue.
final class NowPlayingBottomBar: UIStackView {
    init(onLyrics: @escaping () -> Void, onQueue: @escaping () -> Void) {
        super.init(frame: .zero)
        let lyrics = Self.button(symbol: "quote.bubble", label: "歌词", action: onLyrics)
        let queue = Self.button(symbol: "list.bullet", label: "队列", action: onQueue)
        let route = AVRoutePickerView()
        route.tintColor = UIColor.white.withAlphaComponent(0.7)
        route.activeTintColor = .white
        route.prioritizesVideoDevices = false
        route.accessibilityLabel = "输出设备"
        for view in [lyrics, route, queue] {
            addArrangedSubview(view)
        }
        NSLayoutConstraint.activate([
            route.widthAnchor.constraint(equalToConstant: 44),
            route.heightAnchor.constraint(equalToConstant: 44),
        ])
        distribution = .equalCentering
        alignment = .center
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func button(symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 18, weight: .medium)
        configuration.baseForegroundColor = UIColor.white.withAlphaComponent(0.7)
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label
        return button
    }
}
#endif
