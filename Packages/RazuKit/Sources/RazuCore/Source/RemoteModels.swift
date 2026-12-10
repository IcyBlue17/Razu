import Foundation

/// A song as reported by a source, before it is linked to a `Track`.
public struct RemoteTrack: Hashable, Sendable {
    public var remoteID: String
    public var title: String
    public var artist: String
    public var album: String?
    public var duration: TimeInterval?
    public var isrc: String?
    public var artworkURL: URL?
    public var quality: AudioQuality?
    public var availability: Availability

    public init(
        remoteID: String,
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval? = nil,
        isrc: String? = nil,
        artworkURL: URL? = nil,
        quality: AudioQuality? = nil,
        availability: Availability = .unknown
    ) {
        self.remoteID = remoteID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.isrc = isrc
        self.artworkURL = artworkURL
        self.quality = quality
        self.availability = availability
    }

    public var matchKey: MatchKey {
        MatchKey(title: title, artist: artist)
    }
}

/// A playlist as reported by a source.
public struct RemotePlaylist: Hashable, Sendable {
    public var remoteID: String
    public var name: String
    public var trackCount: Int?
    public var artworkURL: URL?
    /// False for playlists the account follows but does not own; those cannot be synced two-way.
    public var isOwned: Bool

    public init(remoteID: String, name: String, trackCount: Int? = nil, artworkURL: URL? = nil, isOwned: Bool = true) {
        self.remoteID = remoteID
        self.name = name
        self.trackCount = trackCount
        self.artworkURL = artworkURL
        self.isOwned = isOwned
    }
}

/// What playback needs to start a variant.
public enum PlayableAsset: Hashable, Sendable {
    /// A plain HTTP(S) or file URL that AVPlayer can open, with optional request headers.
    case url(URL, headers: [String: String] = [:])
    /// A song only the system Apple Music player can play (DRM). Carries the catalog id.
    case appleMusic(catalogID: String)
}
