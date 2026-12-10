import Foundation

/// One configured connector instance, e.g. "NetEase on my NAS" or "Apple Music".
///
/// A user may configure several sources of the same kind (two NetEase servers, say);
/// each one is its own `Source` with its own credentials.
public struct Source: Identifiable, Hashable, Codable, Sendable {
    public typealias ID = EntityID<Source>

    public var id: ID
    public var kind: SourceKind
    public var displayName: String
    /// Lower values win when Razu picks a variant automatically.
    public var priority: Int
    public var isEnabled: Bool
    public var configuration: SourceConfiguration
    /// Key of this source's secret in the credential store. Secrets never live in the database.
    public var credentialKey: String?

    public init(
        id: ID = ID(),
        kind: SourceKind,
        displayName: String,
        priority: Int,
        isEnabled: Bool = true,
        configuration: SourceConfiguration,
        credentialKey: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.priority = priority
        self.isEnabled = isEnabled
        self.configuration = configuration
        self.credentialKey = credentialKey
    }
}

public enum SourceKind: String, Codable, Sendable, CaseIterable {
    case netease
    case appleMusic
    case local
}

/// Non-secret, per-kind settings of a source.
public enum SourceConfiguration: Hashable, Codable, Sendable {
    /// A self-hosted NeteaseCloudMusicApi server.
    case netease(serverURL: URL)
    /// Apple Music. `storefront` is resolved from MusicKit when nil.
    case appleMusic(storefront: String?)
    /// Files imported into the app sandbox.
    case local
}
