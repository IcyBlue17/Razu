import Foundation

/// One song played, for "continue listening" and history.
public struct PlayEvent: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<PlayEvent>

    public var id: ID
    public var trackID: Track.ID
    /// The playlist it was played from, if any.
    public var playlistID: Playlist.ID?
    public var playedAt: Date

    public init(id: ID = ID(), trackID: Track.ID, playlistID: Playlist.ID?, playedAt: Date = .now) {
        self.id = id
        self.trackID = trackID
        self.playlistID = playlistID
        self.playedAt = playedAt
    }
}
