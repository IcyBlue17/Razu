import GRDB
import RazuCore

// Domain models are plain Codable structs in RazuCore. These conformances let GRDB
// store them directly; nested values (configuration, quality, policy) become JSON.

extension Source: FetchableRecord, PersistableRecord {}
extension Track: FetchableRecord, PersistableRecord {}
extension TrackVariant: FetchableRecord, PersistableRecord {}
extension Playlist: FetchableRecord, PersistableRecord {}
extension PlaylistEntry: FetchableRecord, PersistableRecord {}
extension PlayEvent: FetchableRecord, PersistableRecord {}

extension EntityID: DatabaseValueConvertible {}
extension FractionalIndex: DatabaseValueConvertible {}
extension MatchKey: DatabaseValueConvertible {}
extension SourceKind: DatabaseValueConvertible {}
extension Availability: DatabaseValueConvertible {}
extension Playlist.Kind: DatabaseValueConvertible {}
extension Playlist.SyncMode: DatabaseValueConvertible {}

/// Column names, so queries don't repeat string literals.
enum Columns {
    static let id = Column("id")
    static let priority = Column("priority")
    static let isrc = Column("isrc")
    static let matchKey = Column("matchKey")
    static let trackID = Column("trackID")
    static let sourceID = Column("sourceID")
    static let remoteID = Column("remoteID")
    static let originSourceID = Column("originSourceID")
    static let playlistID = Column("playlistID")
    static let position = Column("position")
    static let name = Column("name")
    static let kind = Column("kind")
    static let updatedAt = Column("updatedAt")
    static let addedAt = Column("addedAt")
    static let playedAt = Column("playedAt")
    static let album = Column("album")
    static let artist = Column("artist")
    static let title = Column("title")
}
