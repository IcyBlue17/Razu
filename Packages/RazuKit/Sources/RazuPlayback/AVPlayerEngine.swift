#if os(iOS)
import AVFoundation
import RazuCore

/// Plays URL assets (NetEase streams, local files) through `AVQueuePlayer`.
///
/// Later this is where an `MTAudioProcessingTap` hooks in for EQ and visualisers.
@MainActor
final class AVPlayerEngine: PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?

    private let player = AVQueuePlayer()
    private var endObserver: (any NSObjectProtocol)?
    private var statusObservation: NSKeyValueObservation?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
    }

    var currentTime: TimeInterval {
        player.currentTime().seconds.finiteOrZero
    }

    var duration: TimeInterval? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite else { return nil }
        return seconds
    }

    func canPlay(_ asset: PlayableAsset) -> Bool {
        if case .url = asset {
            return true
        }
        return false
    }

    func load(_ asset: PlayableAsset) async throws {
        guard case let .url(url, headers) = asset else { throw SourceError.unsupported }

        let urlAsset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        guard try await urlAsset.load(.isPlayable) else { throw SourceError.unsupported }
        // A newer song may have been requested while this one was loading.
        try Task.checkCancellation()

        let item = AVPlayerItem(asset: urlAsset)
        observe(item)
        player.removeAllItems()
        player.insert(item, after: nil)
    }

    func play() async throws {
        player.play()
    }

    func pause() {
        player.pause()
    }

    func stop() {
        player.pause()
        player.removeAllItems()
        statusObservation = nil
    }

    func seek(to time: TimeInterval) {
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func observe(_ item: AVPlayerItem) {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEvent?(.finished) }
        }

        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let error: any Error = item.error ?? SourceError.unsupported
            MainActor.assumeIsolated { self?.onEvent?(.failed(error)) }
        }
    }
}

extension Double {
    var finiteOrZero: Double {
        isFinite ? self : 0
    }
}
#endif
