#if os(iOS)
import Foundation
import RazuPlayback

/// "定时关闭": pauses after a while, or when the current song ends.
@MainActor
public final class SleepTimer {
    enum Option: Equatable {
        case off
        case minutes(Int)
        case endOfTrack

        var title: String {
            switch self {
            case .off: "关闭"
            case let .minutes(minutes): "\(minutes) 分钟"
            case .endOfTrack: "播完这首歌"
            }
        }
    }

    private(set) var option = Option.off
    private let player: PlayerController
    private var task: Task<Void, Never>?

    public init(player: PlayerController) {
        self.player = player
    }

    func set(_ option: Option) {
        task?.cancel()
        self.option = option
        switch option {
        case .off:
            task = nil
        case let .minutes(minutes):
            task = Task { [weak self] in
                try? await Task.sleep(for: .seconds(minutes * 60))
                guard !Task.isCancelled else { return }
                self?.fire()
            }
        case .endOfTrack:
            let current = player.queue.current?.id
            task = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self else { return }
                    let remaining = (player.duration ?? .infinity) - player.elapsed
                    if player.queue.current?.id != current || remaining < 0.3 {
                        fire()
                        return
                    }
                }
            }
        }
    }

    private func fire() {
        player.pause()
        option = .off
        task = nil
    }
}
#endif
