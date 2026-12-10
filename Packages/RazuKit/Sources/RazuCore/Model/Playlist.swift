import Foundation

public struct Playlist: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<Playlist>

    public var id: ID
    public var name: String
    public var kind: Kind
    /// For mirrored playlists: the source the playlist came from.
    public var originSourceID: Source.ID?
    /// For mirrored playlists: the playlist's identifier in its source.
    public var remoteID: String?
    public var syncMode: SyncMode
    /// Overrides the global source priority for this playlist only.
    public var sourcePolicy: SourcePolicy?
    public var artworkURL: URL?
    public var lastSyncedAt: Date?
    public var updatedAt: Date

    public init(
        id: ID = ID(),
        name: String,
        kind: Kind,
        originSourceID: Source.ID? = nil,
        remoteID: String? = nil,
        syncMode: SyncMode = .none,
        sourcePolicy: SourcePolicy? = nil,
        artworkURL: URL? = nil,
        lastSyncedAt: Date? = nil,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.originSourceID = originSourceID
        self.remoteID = remoteID
        self.syncMode = syncMode
        self.sourcePolicy = sourcePolicy
        self.artworkURL = artworkURL
        self.lastSyncedAt = lastSyncedAt
        self.updatedAt = updatedAt
    }
}

extension Playlist {
    public enum Kind: String, Codable, Sendable {
        /// A copy of a playlist that lives in an account (NetEase, Apple Music).
        case mirrored
        /// A playlist owned by Razu. Its songs can come from any mix of sources.
        case razu
    }

    public enum SyncMode: String, Codable, Sendable {
        /// Not synced (Razu playlists).
        case none
        /// The remote playlist is the truth; Razu refreshes its copy.
        case pull
        /// Changes made in Razu are written back to the source as well.
        case twoWay
    }
}

/// Which sources a playlist prefers, overriding the global order.
public struct SourcePolicy: Hashable, Codable, Sendable {
    /// Sources tried first, in order. Sources not listed follow in global priority order.
    public var preferredSources: [Source.ID]
    /// When false, only `preferredSources` are ever used.
    public var allowsFallback: Bool
    /// `nil` follows the app-wide quality setting.
    public var quality: QualityPreference?

    public init(
        preferredSources: [Source.ID] = [],
        allowsFallback: Bool = true,
        quality: QualityPreference? = nil
    ) {
        self.preferredSources = preferredSources
        self.allowsFallback = allowsFallback
        self.quality = quality
    }
}
