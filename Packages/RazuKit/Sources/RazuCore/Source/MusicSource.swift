import Foundation

/// The contract every connector implements.
///
/// Capabilities are split into small protocols so a connector adopts only what it
/// supports, and callers ask with a cast (`source as? any LyricsProviding`).
public protocol MusicSource: AnyObject, Sendable {
    var source: Source { get }
    var capabilities: SourceCapabilities { get }

    /// Checks that the stored credentials still work.
    func connectionStatus() async -> ConnectionStatus
}

public protocol PlaylistProviding: MusicSource {
    func playlists() async throws -> [RemotePlaylist]
    func tracks(inPlaylist remoteID: String) async throws -> [RemoteTrack]
}

public protocol PlaylistEditing: PlaylistProviding {
    func addTracks(_ remoteTrackIDs: [String], toPlaylist remoteID: String) async throws
    func removeTracks(_ remoteTrackIDs: [String], fromPlaylist remoteID: String) async throws
}

public protocol Searching: MusicSource {
    func search(_ query: String, limit: Int) async throws -> [RemoteTrack]
}

public protocol StreamResolving: MusicSource {
    func playableAsset(for remoteID: String, quality: QualityPreference) async throws -> PlayableAsset
}

public protocol LyricsProviding: MusicSource {
    func lyrics(for remoteID: String) async throws -> Lyrics?
}

/// Personalised picks, e.g. NetEase's daily songs or Apple Music's "For You".
public protocol RecommendationProviding: MusicSource {
    func recommendations() async throws -> [Recommendation]
    func tracks(in recommendation: Recommendation) async throws -> [RemoteTrack]
}

/// Liking a song in Razu likes it on its source too.
public protocol LikeSyncing: MusicSource {
    func setLiked(_ liked: Bool, remoteID: String) async throws
}

/// Popular searches, shown when the search field is empty.
public protocol TrendingSearchProviding: MusicSource {
    func trendingSearches() async throws -> [String]
}

public struct SourceCapabilities: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let playlists = Self(rawValue: 1 << 0)
    public static let playlistEditing = Self(rawValue: 1 << 1)
    public static let search = Self(rawValue: 1 << 2)
    public static let lyrics = Self(rawValue: 1 << 3)
    public static let wordTimedLyrics = Self(rawValue: 1 << 4)
    public static let motionArtwork = Self(rawValue: 1 << 5)
    /// Audio flows through Razu's own pipeline, so EQ and visualisers work.
    public static let audioProcessing = Self(rawValue: 1 << 6)
}

public enum ConnectionStatus: Hashable, Sendable {
    case connected(account: String?)
    case signedOut
    case unreachable(reason: String)
}

public enum SourceError: Error, Hashable, Sendable {
    case notSignedIn
    case notFound
    case restricted
    case unsupported
    case server(code: Int, message: String?)
}
