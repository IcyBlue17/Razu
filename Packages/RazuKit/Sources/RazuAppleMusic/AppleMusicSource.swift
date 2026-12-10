#if canImport(MusicKit)
import Foundation
import MusicKit
import RazuCore

/// Apple Music through MusicKit, with lyrics from `AMPClient`.
///
/// Audio is DRM-protected and played by the system (`ApplicationMusicPlayer`), so
/// `playableAsset` returns `.appleMusic(catalogID:)` and EQ never applies to these songs.
public final class AppleMusicSource: PlaylistProviding, Searching, StreamResolving, LyricsProviding {
    public let source: Source
    public let capabilities: SourceCapabilities = [.playlists, .search, .lyrics, .wordTimedLyrics, .motionArtwork]

    private let amp: AMPClient
    private let configuredStorefront: String?

    public init(source: Source, credentials: any CredentialStore, transport: any HTTPTransport) {
        self.source = source
        if case let .appleMusic(storefront) = source.configuration {
            configuredStorefront = storefront
        } else {
            configuredStorefront = nil
        }
        let sourceID = source.id
        self.amp = AMPClient(transport: transport) { [credentials] in
            guard
                let developer = try? credentials.secret(for: CredentialKey.appleMusicDeveloperToken(sourceID)),
                let user = try? credentials.secret(for: CredentialKey.appleMusicMediaUserToken(sourceID))
            else { return nil }
            return AMPClient.Tokens(developerToken: developer, mediaUserToken: user)
        }
    }

    public func connectionStatus() async -> ConnectionStatus {
        switch MusicAuthorization.currentStatus {
        case .authorized:
            let subscription = try? await MusicSubscription.current
            return subscription?.canPlayCatalogContent == true
                ? .connected(account: nil)
                : .unreachable(reason: "没有可用的 Apple Music 订阅")
        case .notDetermined:
            let status = await MusicAuthorization.request()
            guard status == .authorized else { return .signedOut }
            return await connectionStatus()
        default:
            return .signedOut
        }
    }

    // MARK: Playlists

    public func playlists() async throws -> [RemotePlaylist] {
        let response = try await MusicLibraryRequest<MusicKit.Playlist>().response()
        return response.items.map { playlist in
            RemotePlaylist(
                remoteID: playlist.id.rawValue,
                name: playlist.name,
                artworkURL: playlist.artwork?.url(width: 600, height: 600),
                isOwned: playlist.curatorName == nil
            )
        }
    }

    public func tracks(inPlaylist remoteID: String) async throws -> [RemoteTrack] {
        var request = MusicLibraryRequest<MusicKit.Playlist>()
        request.filter(matching: \.id, equalTo: MusicItemID(remoteID))
        guard let playlist = try await request.response().items.first else { throw SourceError.notFound }

        let detailed = try await playlist.with([.tracks])
        return (detailed.tracks ?? []).compactMap { track in
            guard case let .song(song) = track else { return nil }
            return song.remoteTrack
        }
    }

    // MARK: Search, streams, lyrics

    public func search(_ query: String, limit: Int) async throws -> [RemoteTrack] {
        var request = MusicCatalogSearchRequest(term: query, types: [Song.self])
        request.limit = min(limit, 25)
        return try await request.response().songs.map(\.remoteTrack)
    }

    public func playableAsset(for remoteID: String, quality: QualityPreference) async throws -> PlayableAsset {
        .appleMusic(catalogID: remoteID)
    }

    public func lyrics(for remoteID: String) async throws -> Lyrics? {
        try await amp.lyrics(songID: remoteID, storefront: try await storefront())
    }

    public func motionArtwork(albumID: String) async throws -> URL? {
        try await amp.motionArtwork(albumID: albumID, storefront: try await storefront())
    }

    private func storefront() async throws -> String {
        if let configuredStorefront { return configuredStorefront }
        return try await MusicDataRequest.currentCountryCode
    }
}

extension Song {
    var remoteTrack: RemoteTrack {
        // Library songs have "i."-prefixed ids; playback resolves either kind.
        RemoteTrack(
            remoteID: id.rawValue,
            title: title,
            artist: artistName,
            album: albumTitle,
            duration: duration,
            isrc: isrc,
            artworkURL: artwork?.url(width: 600, height: 600),
            quality: audioVariants?.contains(.lossless) == true ? AudioQuality(tier: .lossless) : AudioQuality(tier: .high),
            availability: .playable
        )
    }
}
#endif
