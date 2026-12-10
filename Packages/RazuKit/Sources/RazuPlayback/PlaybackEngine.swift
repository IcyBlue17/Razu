#if os(iOS)
import Foundation
import RazuCore

/// Plays one asset at a time. `PlayerController` owns the queue and picks the engine.
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((EngineEvent) -> Void)? { get set }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval? { get }

    func canPlay(_ asset: PlayableAsset) -> Bool
    /// Prepares `asset` and throws if it cannot be played, so the caller can fall back.
    func load(_ asset: PlayableAsset) async throws
    func play()
    func pause()
    func stop()
    func seek(to time: TimeInterval)
}

enum EngineEvent {
    case finished
    case failed(any Error)
}
#endif
