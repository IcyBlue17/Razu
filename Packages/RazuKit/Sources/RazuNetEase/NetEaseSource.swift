import Foundation
import RazuCore
import RazuLyrics
import Synchronization

/// NetEase Cloud Music through the user's own NeteaseCloudMusicApi server.
public final class NetEaseSource: PlaylistEditing, Searching, StreamResolving, LyricsProviding,
    RecommendationProviding, LikeSyncing, TrendingSearchProviding {
    public let source: Source
    public let capabilities: SourceCapabilities = [
        .playlists, .playlistEditing, .search, .lyrics, .wordTimedLyrics, .audioProcessing,
    ]

    private let client: NetEaseClient
    private let credentials: any CredentialStore
    private let cachedUserID = Mutex<Int?>(nil)

    public init(source: Source, serverURL: URL, credentials: any CredentialStore, transport: any HTTPTransport) {
        self.source = source
        self.credentials = credentials
        let key = source.credentialKey ?? CredentialKey.neteaseCookie(source.id)
        client = NetEaseClient(
            serverURL: serverURL,
            transport: transport,
            cookie: { [credentials] in try? credentials.secret(for: key) }
        )
    }

    public func connectionStatus() async -> ConnectionStatus {
        do {
            let status = try await client.get("login/status", as: NetEaseDTO.LoginStatus.self)
            guard let profile = status.data.profile else { return .signedOut }
            cachedUserID.withLock { $0 = profile.userId }
            return .connected(account: profile.nickname)
        } catch {
            return .unreachable(reason: String(describing: error))
        }
    }

    // MARK: Playlists

    public func playlists() async throws -> [RemotePlaylist] {
        let userID = try await userID()
        let response = try await client.get(
            "user/playlist",
            ["uid": String(userID), "limit": "1000"],
            as: NetEaseDTO.UserPlaylists.self
        )
        return response.playlist.map { $0.remotePlaylist(ownerID: userID) }
    }

    public func tracks(inPlaylist remoteID: String) async throws -> [RemoteTrack] {
        // Page by the playlist's declared size: pages can come back short when songs were
        // taken down, so a short page doesn't mean the end.
        let detail = try await client.get("playlist/detail", ["id": remoteID], as: NetEaseDTO.PlaylistDetail.self)
        let total = detail.playlist.trackCount ?? 0
        let pageSize = 500
        var tracks: [RemoteTrack] = []
        var offset = 0
        repeat {
            let page = try await client.get(
                "playlist/track/all",
                ["id": remoteID, "limit": String(pageSize), "offset": String(offset)],
                as: NetEaseDTO.PlaylistTracks.self
            )
            let privileges = Dictionary((page.privileges ?? []).map { ($0.id, $0) }) { first, _ in first }
            tracks += page.songs.map { $0.remoteTrack(privilege: privileges[$0.id]) }
            offset += pageSize
        } while offset < total
        return tracks
    }

    public func addTracks(_ remoteTrackIDs: [String], toPlaylist remoteID: String) async throws {
        try await editPlaylist(remoteID, operation: "add", tracks: remoteTrackIDs)
    }

    public func removeTracks(_ remoteTrackIDs: [String], fromPlaylist remoteID: String) async throws {
        try await editPlaylist(remoteID, operation: "del", tracks: remoteTrackIDs)
    }

    private func editPlaylist(_ remoteID: String, operation: String, tracks: [String]) async throws {
        _ = try await client.get(
            "playlist/tracks",
            ["op": operation, "pid": remoteID, "tracks": tracks.joined(separator: ",")],
            as: NetEaseDTO.Status.self
        )
    }

    // MARK: Search, streams, lyrics

    public func search(_ query: String, limit: Int) async throws -> [RemoteTrack] {
        let response = try await client.get(
            "cloudsearch",
            ["keywords": query, "limit": String(limit), "type": "1"],
            as: NetEaseDTO.SearchResult.self
        )
        return (response.result?.songs ?? []).map { $0.remoteTrack(privilege: nil) }
    }

    public func playableAsset(for remoteID: String, quality: QualityPreference) async throws -> PlayableAsset {
        let response = try await client.get(
            "song/url/v1",
            ["id": remoteID, "level": quality.neteaseLevel],
            as: NetEaseDTO.SongURLs.self
        )
        guard let item = response.data.first, let url = item.url else { throw SourceError.restricted }
        // A trial clip is worse than falling back to another source.
        guard item.freeTrialInfo == nil else { throw SourceError.restricted }
        return .url(url.upgradedToHTTPS)
    }

    public func lyrics(for remoteID: String) async throws -> Lyrics? {
        let response = try await client.get("lyric/new", ["id": remoteID], as: NetEaseDTO.Lyric.self)
        let translation = response.tlyric?.lyric ?? response.ytlrc?.lyric

        if let yrc = response.yrc?.lyric, let wordTimed = YRCParser.parse(yrc) {
            return translation.map { LRCParser.merging(translation: $0, into: wordTimed, tolerance: 0.6) } ?? wordTimed
        }
        guard let lrc = response.lrc?.lyric, !lrc.isEmpty else { return nil }
        let lyrics = LRCParser.parse(lrc)
        return translation.map { LRCParser.merging(translation: $0, into: lyrics) } ?? lyrics
    }

    // MARK: Recommendations, likes, trending

    /// Daily songs first, then the daily recommended playlists.
    public func recommendations() async throws -> [Recommendation] {
        async let songs = client.get("recommend/songs", as: NetEaseDTO.DailySongs.self)
        async let playlists = client.get("recommend/resource", as: NetEaseDTO.RecommendedPlaylists.self)

        let daily = try await songs.data.dailySongs.map { song in
            let track = song.remoteTrack(privilege: nil)
            return Recommendation(
                remoteID: track.remoteID,
                title: track.title,
                subtitle: track.artist,
                artworkURL: track.artworkURL,
                kind: .track(track)
            )
        }
        let lists = await ((try? playlists.recommend) ?? []).map { item in
            Recommendation(remoteID: String(item.id), title: item.name, subtitle: item.copywriter, artworkURL: item.picUrl, kind: .playlist)
        }
        return daily + lists
    }

    public func tracks(in recommendation: Recommendation) async throws -> [RemoteTrack] {
        switch recommendation.kind {
        case let .track(track): [track]
        case .playlist: try await tracks(inPlaylist: recommendation.remoteID)
        case .album, .station: []
        }
    }

    public func setLiked(_ liked: Bool, remoteID: String) async throws {
        _ = try await client.get("like", ["id": remoteID, "like": liked ? "true" : "false"], as: NetEaseDTO.Status.self)
    }

    public func trendingSearches() async throws -> [String] {
        try await client.get("search/hot/detail", as: NetEaseDTO.HotSearches.self).data.map(\.searchWord)
    }

    // MARK: Account

    private func userID() async throws -> Int {
        if let cached = cachedUserID.withLock({ $0 }) {
            return cached
        }
        let status = try await client.get("login/status", as: NetEaseDTO.LoginStatus.self)
        guard let profile = status.data.profile else { throw SourceError.notSignedIn }
        cachedUserID.withLock { $0 = profile.userId }
        return profile.userId
    }
}

extension URL {
    /// NetEase CDNs serve the same paths over HTTPS; ATS rejects plain HTTP.
    var upgradedToHTTPS: URL {
        guard scheme == "http", var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        components.scheme = "https"
        return components.url ?? self
    }
}
