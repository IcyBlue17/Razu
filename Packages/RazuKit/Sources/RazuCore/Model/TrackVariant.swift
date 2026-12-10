import Foundation

/// One `Track` as it exists on one `Source`.
public struct TrackVariant: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<TrackVariant>

    public var id: ID
    public var trackID: Track.ID
    public var sourceID: Source.ID
    /// The song's identifier inside its source (NetEase song id, Apple Music catalog id, file path…).
    public var remoteID: String
    public var quality: AudioQuality?
    public var availability: Availability
    /// 1.0 when the variant was linked by hand or by ISRC; lower when matched by name.
    public var matchConfidence: Double
    public var artworkURL: URL?
    public var lastCheckedAt: Date?

    public init(
        id: ID = ID(),
        trackID: Track.ID,
        sourceID: Source.ID,
        remoteID: String,
        quality: AudioQuality? = nil,
        availability: Availability = .unknown,
        matchConfidence: Double = 1,
        artworkURL: URL? = nil,
        lastCheckedAt: Date? = nil
    ) {
        self.id = id
        self.trackID = trackID
        self.sourceID = sourceID
        self.remoteID = remoteID
        self.quality = quality
        self.availability = availability
        self.matchConfidence = matchConfidence
        self.artworkURL = artworkURL
        self.lastCheckedAt = lastCheckedAt
    }
}

public enum Availability: String, Codable, Sendable {
    case playable
    /// Only a preview, or only playable with a membership the account lacks.
    case restricted
    case unavailable
    case unknown

    public var canPlay: Bool {
        switch self {
        case .playable, .unknown: true
        case .restricted, .unavailable: false
        }
    }
}
