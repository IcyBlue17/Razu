#if os(iOS)
import AVFoundation
import Observation

/// Configures the audio session and reports output changes, e.g. headphones plugged in.
@MainActor
@Observable
public final class AudioSessionController {
    public struct Output: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case speaker
            case wired
            case bluetooth
            case airPlay
            case usb
            case carPlay
            case other
        }

        public var name: String
        public var kind: Kind
        /// Stable per device; use it as the key for per-headphone settings.
        public var uid: String

        public var isHeadphones: Bool {
            kind == .wired || kind == .bluetooth || kind == .usb
        }
    }

    public enum RouteEvent: Sendable {
        case connected(Output)
        case disconnected(Output)
    }

    public private(set) var output: Output?
    /// Called on every output change; the UI uses it for the "headphones connected" moment.
    @ObservationIgnored public var onRouteEvent: ((RouteEvent) -> Void)?
    /// Called when headphones are unplugged, the conventional moment to pause.
    @ObservationIgnored public var onOldDeviceUnavailable: (() -> Void)?
    /// Called when a call or another app interrupts playback (`true`) and when it ends
    /// with permission to resume (`false`).
    @ObservationIgnored public var onInterruption: ((_ began: Bool) -> Void)?

    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    public init() {}

    public func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try session.setActive(true)
        output = Self.currentOutput()

        guard observers.isEmpty else { return }
        let routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let previous = (notification.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription)?
                .outputs.first.map(Self.output(from:))
            MainActor.assumeIsolated {
                self?.routeChanged(reason: rawReason.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)), previous: previous)
            }
        }
        let interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                switch type {
                case .began: self?.onInterruption?(true)
                case .ended where options.contains(.shouldResume): self?.onInterruption?(false)
                default: break
                }
            }
        }
        observers = [routeObserver, interruptionObserver]
    }

    private func routeChanged(reason: AVAudioSession.RouteChangeReason?, previous: Output?) {
        output = Self.currentOutput()
        switch reason {
        case .newDeviceAvailable:
            if let output {
                onRouteEvent?(.connected(output))
            }
        case .oldDeviceUnavailable:
            if let previous {
                onRouteEvent?(.disconnected(previous))
            }
            onOldDeviceUnavailable?()
        default:
            break
        }
    }

    private static func currentOutput() -> Output? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first.map(output(from:))
    }

    private nonisolated static func output(from port: AVAudioSessionPortDescription) -> Output {
        let kind: Output.Kind = switch port.portType {
        case .builtInSpeaker, .builtInReceiver: .speaker
        case .headphones, .lineOut: .wired
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: .bluetooth
        case .airPlay: .airPlay
        case .usbAudio: .usb
        case .carAudio: .carPlay
        default: .other
        }
        return Output(name: port.portName, kind: kind, uid: port.uid)
    }
}
#endif
