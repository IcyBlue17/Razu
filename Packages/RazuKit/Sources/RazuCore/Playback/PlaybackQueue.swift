/// One song waiting to be played, with its variants already ranked by `VariantResolver`.
public struct QueueItem: Identifiable, Hashable, Sendable {
    public let id: EntityID<QueueItem>
    public var track: Track
    /// Playback tries these in order and falls back to the next one on failure.
    public var candidates: [TrackVariant]

    public init(track: Track, candidates: [TrackVariant]) {
        id = EntityID()
        self.track = track
        self.candidates = candidates
    }
}

/// The play queue: ordering, shuffle and repeat, with no knowledge of audio.
public struct PlaybackQueue: Hashable, Sendable {
    public enum RepeatMode: String, Hashable, Sendable, CaseIterable {
        case off
        case all
        case one
    }

    public private(set) var items: [QueueItem] = []
    public private(set) var currentIndex: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false
    /// The order before shuffling, so turning shuffle off restores it.
    private var unshuffled: [QueueItem]?

    public init() {}

    public var current: QueueItem? {
        currentIndex.map { items[$0] }
    }

    public var upcoming: ArraySlice<QueueItem> {
        guard let currentIndex else { return items[...] }
        return items[(currentIndex + 1)...]
    }

    public mutating func replace(with items: [QueueItem], startingAt index: Int = 0) {
        self.items = items
        unshuffled = nil
        isShuffled = false
        currentIndex = items.indices.contains(index) ? index : nil
    }

    public mutating func playNext(_ newItems: [QueueItem]) {
        let insertion = currentIndex.map { $0 + 1 } ?? items.endIndex
        items.insert(contentsOf: newItems, at: insertion)
        unshuffled?.append(contentsOf: newItems)
        if currentIndex == nil, !items.isEmpty {
            currentIndex = 0
        }
    }

    public mutating func append(_ newItems: [QueueItem]) {
        items.append(contentsOf: newItems)
        unshuffled?.append(contentsOf: newItems)
        if currentIndex == nil, !items.isEmpty {
            currentIndex = 0
        }
    }

    public mutating func remove(_ id: QueueItem.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        unshuffled?.removeAll { $0.id == id }
        guard let current = currentIndex else { return }
        if index < current {
            currentIndex = current - 1
        } else if index == current, !items.indices.contains(current) {
            currentIndex = repeatMode == .all && !items.isEmpty ? 0 : nil
        }
    }

    /// Moves an upcoming song to `offset` within `upcoming` (0 = plays next).
    /// The current song and history don't move.
    public mutating func moveUpcoming(_ id: QueueItem.ID, to offset: Int) {
        let first = currentIndex.map { $0 + 1 } ?? 0
        guard let from = items.firstIndex(where: { $0.id == id }), from >= first else { return }
        let item = items.remove(at: from)
        let target = min(max(first + offset, first), items.endIndex)
        items.insert(item, at: target)
    }

    /// Advances after a song ends. `userInitiated` skips ignore repeat-one.
    @discardableResult
    public mutating func advance(userInitiated: Bool = false) -> QueueItem? {
        guard let index = currentIndex else { return nil }
        if repeatMode == .one, !userInitiated {
            return current
        }
        if index + 1 < items.count {
            currentIndex = index + 1
        } else if repeatMode != .off {
            currentIndex = 0
        } else {
            currentIndex = nil
        }
        return current
    }

    @discardableResult
    public mutating func goBack() -> QueueItem? {
        guard let index = currentIndex else { return nil }
        if index > 0 {
            currentIndex = index - 1
        } else if repeatMode == .all {
            currentIndex = items.count - 1
        }
        return current
    }

    public mutating func jump(to id: QueueItem.ID) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            currentIndex = index
        }
    }

    /// Shuffles everything after the current song; the current song keeps playing.
    public mutating func setShuffled(_ shuffled: Bool, using generator: inout some RandomNumberGenerator) {
        guard shuffled != isShuffled else { return }
        let current = current
        if shuffled {
            unshuffled = items
            var rest = items.filter { $0.id != current?.id }
            rest.shuffle(using: &generator)
            items = (current.map { [$0] } ?? []) + rest
            currentIndex = current == nil ? (items.isEmpty ? nil : 0) : 0
        } else if let original = unshuffled {
            items = original
            currentIndex = current.flatMap { item in items.firstIndex { $0.id == item.id } }
            unshuffled = nil
        }
        isShuffled = shuffled
    }

    public mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }
}
