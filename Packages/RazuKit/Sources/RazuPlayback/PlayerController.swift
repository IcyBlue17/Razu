#if os(iOS)
import Foundation
import Observation
import RazuCore

/// Where the current queue came from.
public struct QueueOrigin: Hashable, Sendable {
    public var title: String
    public var playlistID: Playlist.ID?

    public init(title: String, playlistID: Playlist.ID? = nil) {
        self.title = title
        self.playlistID = playlistID
    }
}

/// The app's single player. Owns the queue, picks an engine per song and falls back
/// to the next variant when one fails.
@MainActor
@Observable
public final class PlayerController {
    public enum State: Equatable, Sendable {
        case idle
        case loading
        case playing
        case paused
        /// Every candidate of the current song failed.
        case failed(message: String)
    }

    public private(set) var queue = PlaybackQueue()
    public private(set) var state: State = .idle
    /// The variant actually playing, which may differ from the first candidate after a fallback.
    public private(set) var currentVariant: TrackVariant?
    public var quality: QualityPreference = .best
    /// The playlist the queue was started from, for "Playing from …" and history.
    public private(set) var origin: QueueOrigin?

    /// Called when the song, the state or the position jumps. Drives Now Playing.
    @ObservationIgnored public var onChange: (() -> Void)?

    public var elapsed: TimeInterval {
        activeEngine?.currentTime ?? 0
    }

    public var duration: TimeInterval? {
        activeEngine?.duration ?? queue.current?.track.duration
    }

    @ObservationIgnored private let registry: SourceRegistry
    @ObservationIgnored private let engines: [any PlaybackEngine]
    @ObservationIgnored private var activeEngine: (any PlaybackEngine)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    public init(registry: SourceRegistry) {
        self.registry = registry
        engines = [AVPlayerEngine(), MusicKitEngine()]
        for engine in engines {
            engine.onEvent = { [weak self] event in self?.handle(event) }
        }
    }

    // MARK: Queue

    public func play(_ items: [QueueItem], startingAt index: Int = 0, from origin: QueueOrigin? = nil) {
        self.origin = origin
        queue.replace(with: items, startingAt: index)
        loadCurrent()
    }

    /// Fills the queue without starting playback (state restoration, previews).
    public func prepare(_ items: [QueueItem], startingAt index: Int = 0, from origin: QueueOrigin? = nil) {
        self.origin = origin
        queue.replace(with: items, startingAt: index)
        setState(.paused)
        onChange?()
    }

    public func playNext(_ items: [QueueItem]) {
        queue.playNext(items)
    }

    public func append(_ items: [QueueItem]) {
        queue.append(items)
    }

    public func remove(_ id: QueueItem.ID) {
        let wasCurrent = queue.current?.id == id
        queue.remove(id)
        if wasCurrent {
            loadCurrent()
        }
    }

    /// Reorders the upcoming songs (queue drag and drop).
    public func moveUpcoming(_ id: QueueItem.ID, to offset: Int) {
        queue.moveUpcoming(id, to: offset)
    }

    public func setRepeatMode(_ mode: PlaybackQueue.RepeatMode) {
        queue.repeatMode = mode
    }

    public func setShuffled(_ shuffled: Bool) {
        queue.setShuffled(shuffled)
    }

    public func jump(to id: QueueItem.ID) {
        queue.jump(to: id)
        loadCurrent()
    }

    // MARK: Transport

    public func togglePlayPause() {
        switch state {
        case .playing: pause()
        case .paused where activeEngine == nil: loadCurrent()
        case .paused: resume()
        case .idle, .failed: loadCurrent()
        case .loading: break
        }
    }

    public func pause() {
        activeEngine?.pause()
        if state == .playing {
            setState(.paused)
        }
    }

    public func resume() {
        guard let engine = activeEngine, state == .paused else { return }
        setState(.playing)
        Task {
            do {
                try await engine.play()
            } catch {
                setState(.failed(message: String(describing: error)))
            }
        }
    }

    public func next() {
        queue.advance(userInitiated: true)
        loadCurrent()
    }

    /// Restarts the song when more than three seconds in, like every other player.
    public func previous() {
        if elapsed > 3 {
            seek(to: 0)
        } else {
            queue.goBack()
            loadCurrent()
        }
    }

    public func seek(to time: TimeInterval) {
        activeEngine?.seek(to: time)
        onChange?()
    }

    // MARK: Loading

    private func setState(_ newState: State) {
        guard newState != state else { return }
        state = newState
        onChange?()
    }

    private func loadCurrent(startAt: TimeInterval = 0) {
        loadTask?.cancel()
        activeEngine?.stop()
        activeEngine = nil
        currentVariant = nil

        guard let item = queue.current else {
            setState(.idle)
            return
        }
        setState(.loading)
        loadTask = Task { await load(item, startAt: startAt) }
    }

    /// Tries each candidate in order. `startAt` resumes a song after a mid-song fallback.
    private func load(_ item: QueueItem, startAt: TimeInterval) async {
        var lastError: (any Error)?
        for variant in item.candidates {
            guard !Task.isCancelled else { return }
            do {
                guard let resolver = registry[variant.sourceID] as? any StreamResolving else { continue }
                let asset = try await resolver.playableAsset(for: variant.remoteID, quality: quality)
                guard let engine = engines.first(where: { $0.canPlay(asset) }) else { continue }
                try await engine.load(asset)
                guard !Task.isCancelled else { return }

                if startAt > 0 {
                    engine.seek(to: startAt)
                }
                activeEngine = engine
                currentVariant = variant
                try await engine.play()
                setState(.playing)
                return
            } catch is CancellationError {
                return
            } catch {
                lastError = error
            }
        }
        guard !Task.isCancelled else { return }
        setState(.failed(message: lastError.map { String(describing: $0) } ?? "没有可播放的来源"))
    }

    private func handle(_ event: EngineEvent) {
        switch event {
        case .finished:
            queue.advance()
            loadCurrent()
        case let .failed(error):
            // A stream died mid-song: try the remaining candidates from the same position.
            guard let item = queue.current, let failed = currentVariant else {
                setState(.failed(message: String(describing: error)))
                return
            }
            let remaining = Array(item.candidates.drop(while: { $0.id != failed.id }).dropFirst())
            let position = elapsed
            loadTask?.cancel()
            activeEngine?.stop()
            activeEngine = nil
            setState(.loading)
            loadTask = Task { await load(QueueItem(track: item.track, candidates: remaining), startAt: position) }
        }
    }
}
#endif
