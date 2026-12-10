import Foundation

/// One row of a playlist.
public struct PlaylistEntry: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<PlaylistEntry>

    public var id: ID
    public var playlistID: Playlist.ID
    public var trackID: Track.ID
    /// Sort key. Inserting between two rows never renumbers the others.
    public var position: FractionalIndex
    /// The variant the user picked for this row. `nil` means "choose for me".
    public var pinnedVariantID: TrackVariant.ID?
    public var addedAt: Date

    public init(
        id: ID = ID(),
        playlistID: Playlist.ID,
        trackID: Track.ID,
        position: FractionalIndex,
        pinnedVariantID: TrackVariant.ID? = nil,
        addedAt: Date = .now
    ) {
        self.id = id
        self.playlistID = playlistID
        self.trackID = trackID
        self.position = position
        self.pinnedVariantID = pinnedVariantID
        self.addedAt = addedAt
    }
}
