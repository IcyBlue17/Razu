#if canImport(MusicKit)
import Foundation
import MusicKit
import RazuCore

/// Apple Music through MusicKit, with lyrics from `AMPClient`.
///
/// Audio is DRM-protected and played by the system (`ApplicationMusicPlayer`), so
/// `playableAsset` returns `.appleMusic(catalogID:)` and EQ never applies to these songs.
public final class AppleMusicSource: PlaylistProviding, Searching, StreamResolving, LyricsProviding,
    RecommendationProviding, LikeSyncing
{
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
        amp = AMPClient(transport: transport) { [credentials] in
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
        return try await Self.allItems(response.items).map { playlist in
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
        let tracks = try await Self.allItems(detailed.tracks ?? [])
        return tracks.compactMap { track in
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
        try await amp.lyrics(songID: remoteID, storefront: storefront())
    }

    public func motionArtwork(albumID: String) async throws -> URL? {
        try await amp.motionArtwork(albumID: albumID, storefront: storefront())
    }

    /// MusicKit returns collections a batch at a time; follow them to the end.
    private static func allItems<Item>(_ first: MusicItemCollection<Item>) async throws -> [Item] {
        var items = Array(first)
        var batch = first
        while batch.hasNextBatch, let next = try await batch.nextBatch() {
            items += next
            batch = next
        }
        return items
    }

    // MARK: Recommendations and likes

    public func recommendations() async throws -> [Recommendation] {
        let response = try await MusicPersonalRecommendationsRequest().response()
        return response.recommendations.flatMap { group in
            group.items.compactMap { item -> Recommendation? in
                switch item {
                case let .album(album):
                    Recommendation(
                        remoteID: album.id.rawValue,
                        title: album.title,
                        subtitle: album.artistName,
                        artworkURL: album.artwork?.url(width: 600, height: 600),
                        kind: .album
                    )
                case let .playlist(playlist):
                    Recommendation(
                        remoteID: playlist.id.rawValue,
                        title: playlist.name,
                        subtitle: playlist.curatorName,
                        artworkURL: playlist.artwork?.url(width: 600, height: 600),
                        kind: .playlist
                    )
                default:
                    nil
                }
            }
        }
    }

    public func tracks(in recommendation: Recommendation) async throws -> [RemoteTrack] {
        let id = MusicItemID(recommendation.remoteID)
        switch recommendation.kind {
        case let .track(track):
            return [track]
        case .album:
            let request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: id)
            guard let album = try await request.response().items.first else { throw SourceError.notFound }
            let tracks = try await Self.allItems(try await album.with([.tracks]).tracks ?? [])
            return tracks.compactMap(\.songRemoteTrack)
        case .playlist:
            let request = MusicCatalogResourceRequest<MusicKit.Playlist>(matching: \.id, equalTo: id)
            guard let playlist = try await request.response().items.first else { throw SourceError.notFound }
            let tracks = try await Self.allItems(try await playlist.with([.tracks]).tracks ?? [])
            return tracks.compactMap(\.songRemoteTrack)
        case .station:
            return []
        }
    }

    /// "Love" in Apple Music is a rating of 1 on the song.
    public func setLiked(_ liked: Bool, remoteID: String) async throws {
        guard let url = URL(string: "https://api.music.apple.com/v1/me/ratings/songs/\(remoteID)") else { return }
        var request = URLRequest(url: url)
        if liked {
            request.httpMethod = "PUT"
            request.httpBody = Data(#"{"type":"rating","attributes":{"value":1}}"#.utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else {
            request.httpMethod = "DELETE"
        }
        _ = try await MusicDataRequest(urlRequest: request).response()
    }

    private func storefront() async throws -> String {
        if let configuredStorefront {
            return configuredStorefront
        }
        return try await MusicDataRequest.currentCountryCode
    }
}

extension MusicKit.Track {
    var songRemoteTrack: RemoteTrack? {
        guard case let .song(song) = self else { return nil }
        return song.remoteTrack
    }
}

extension Song {
    /// Library songs carry an "i."-prefixed id; their play parameters still name the catalog song.
    var catalogID: String? {
        guard !id.rawValue.hasPrefix("i.") else {
            guard let parameters = playParameters,
                  let data = try? JSONEncoder().encode(parameters),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            return object["catalogId"] as? String
        }
        return id.rawValue
    }

    var appleQuality: AudioQuality {
        let variants = audioVariants ?? []
        let tier: AudioQuality.Tier = variants.contains(.highResolutionLossless) ? .hiRes
            : variants.contains(.lossless) ? .lossless : .high
        return AudioQuality(tier: tier, isSpatial: variants.contains(.dolbyAtmos))
    }

    var remoteTrack: RemoteTrack {
        // Prefer the catalog id: lyrics and motion artwork only exist for catalog songs.
        RemoteTrack(
            remoteID: catalogID ?? id.rawValue,
            title: title,
            artist: artistName,
            album: albumTitle,
            duration: duration,
            isrc: isrc,
            artworkURL: artwork?.url(width: 600, height: 600),
            quality: appleQuality,
            format: audioVariants?.contains(.lossless) == true ? "ALAC" : "AAC",
            availability: .playable
        )
    }
}
#endif
