#if os(iOS)
import Foundation
import MusicKit
import RazuCore

/// Plays Apple Music songs through the system `ApplicationMusicPlayer` (DRM audio).
@MainActor
final class MusicKitEngine: PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?

    private let player = ApplicationMusicPlayer.shared
    private var loadedDuration: TimeInterval?
    private var watcher: Task<Void, Never>?

    var currentTime: TimeInterval {
        player.playbackTime
    }

    var duration: TimeInterval? {
        loadedDuration
    }

    func canPlay(_ asset: PlayableAsset) -> Bool {
        if case .appleMusic = asset {
            return true
        }
        return false
    }

    func load(_ asset: PlayableAsset) async throws {
        guard case let .appleMusic(id) = asset else { throw SourceError.unsupported }
        let song = try await Self.song(id: MusicItemID(id))
        try Task.checkCancellation()
        loadedDuration = song.duration
        player.queue = [song]
        try await Self.prepare()
        try Task.checkCancellation()
    }

    func play() async throws {
        try await Self.startPlaying()
        watchForEnd()
    }

    /// `ApplicationMusicPlayer` isn't Sendable; its async calls run from a nonisolated
    /// context so the shared instance never crosses an isolation boundary.
    private nonisolated static func prepare() async throws {
        try await ApplicationMusicPlayer.shared.prepareToPlay()
    }

    private nonisolated static func startPlaying() async throws {
        try await ApplicationMusicPlayer.shared.play()
    }

    func pause() {
        player.pause()
        watcher?.cancel()
    }

    func stop() {
        player.stop()
        watcher?.cancel()
    }

    func seek(to time: TimeInterval) {
        player.playbackTime = time
    }

    /// `ApplicationMusicPlayer` has no "did finish" callback, so watch the clock. A stop
    /// only counts as the end once playback has actually started, so a slow start is
    /// never mistaken for a finished song.
    private func watchForEnd() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            var hasStarted = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                let status = player.state.playbackStatus
                if status == .playing {
                    hasStarted = true
                }
                let nearEnd = loadedDuration.map { currentTime >= $0 - 1.5 } ?? false
                if hasStarted, status == .stopped || (status == .paused && nearEnd) {
                    onEvent?(.finished)
                    return
                }
            }
        }
    }

    private static func song(id: MusicItemID) async throws -> Song {
        if id.rawValue.hasPrefix("i.") {
            var request = MusicLibraryRequest<Song>()
            request.filter(matching: \.id, equalTo: id)
            if let song = try await request.response().items.first {
                return song
            }
        } else {
            let request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: id)
            if let song = try await request.response().items.first {
                return song
            }
        }
        throw SourceError.notFound
    }
}
#endif
