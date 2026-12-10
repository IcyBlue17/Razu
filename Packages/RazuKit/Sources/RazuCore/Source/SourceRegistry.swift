import Synchronization

/// The live connector for each configured source.
public final class SourceRegistry: Sendable {
    private let connectors = Mutex<[Source.ID: any MusicSource]>([:])

    public init() {}

    public subscript(id: Source.ID) -> (any MusicSource)? {
        connectors.withLock { $0[id] }
    }

    public var all: [any MusicSource] {
        connectors.withLock { Array($0.values) }
    }

    public func register(_ connector: any MusicSource) {
        connectors.withLock { $0[connector.source.id] = connector }
    }

    public func unregister(_ id: Source.ID) {
        _ = connectors.withLock { $0.removeValue(forKey: id) }
    }
}
