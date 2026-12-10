#if os(iOS)
import MediaPlayer
import RazuCore
import UIKit

/// Lock screen, Control Center and headphone-button integration.
@MainActor
public final class NowPlayingController {
    private let player: PlayerController
    private let center = MPRemoteCommandCenter.shared()

    public init(player: PlayerController) {
        self.player = player
        registerCommands()
        player.onChange = { [weak self] in self?.update() }
    }

    /// Call after the song, state or position changes.
    public func update(artwork: UIImage? = nil) {
        guard let track = player.queue.current?.track else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: player.state == .playing ? 1.0 : 0.0,
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if let duration = player.duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork {
            info[MPMediaItemPropertyArtwork] = Self.mediaArtwork(artwork)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Built outside the main actor: MediaPlayer calls the handler on a background queue.
    private nonisolated static func mediaArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func registerCommands() {
        center.playCommand.addTarget { [weak self] _ in self?.run { $0.resume() } ?? .commandFailed }
        center.pauseCommand.addTarget { [weak self] _ in self?.run { $0.pause() } ?? .commandFailed }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.run { $0.togglePlayPause() } ?? .commandFailed }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.run { $0.next() } ?? .commandFailed }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.run { $0.previous() } ?? .commandFailed }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            return self?.run { $0.seek(to: position) } ?? .commandFailed
        }
    }

    private nonisolated func run(_ action: @escaping @MainActor (PlayerController) -> Void) -> MPRemoteCommandHandlerStatus {
        MainActor.assumeIsolated { action(player) }
        return .success
    }
}
#endif
