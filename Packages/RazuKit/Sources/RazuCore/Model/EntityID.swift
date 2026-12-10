import Foundation

/// A strongly typed identifier.
///
/// `EntityID<Track>` and `EntityID<Playlist>` are distinct types, so the compiler
/// stops a playlist id from being passed where a track id is expected.
public struct EntityID<Entity>: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// A new random identifier.
    public init() {
        rawValue = UUID().uuidString.lowercased()
    }
}

extension EntityID: CustomStringConvertible {
    public var description: String {
        rawValue
    }
}

extension EntityID: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }
}
