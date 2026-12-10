import Foundation

/// A logical song, independent of where it is played from.
///
/// The same song on NetEase and on Apple Music is one `Track` with two `TrackVariant`s.
public struct Track: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<Track>

    public var id: ID
    public var title: String
    public var artist: String
    public var album: String?
    public var duration: TimeInterval?
    public var isrc: String?
    /// Normalised title + artist, used to find the same song on another source.
    public var matchKey: MatchKey
    /// The variant to use everywhere unless a playlist row pins another one.
    public var preferredVariantID: TrackVariant.ID?
    public var isLiked: Bool
    public var addedAt: Date

    public init(
        id: ID = ID(),
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval? = nil,
        isrc: String? = nil,
        preferredVariantID: TrackVariant.ID? = nil,
        isLiked: Bool = false,
        addedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.isrc = isrc
        matchKey = MatchKey(title: title, artist: artist)
        self.preferredVariantID = preferredVariantID
        self.isLiked = isLiked
        self.addedAt = addedAt
    }
}
