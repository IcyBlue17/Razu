import Foundation
import RazuCore

/// A pretend source with fixed songs, playlists and recommendations, used with `-RazuDemo YES`
/// so screenshots and UI tests run without accounts or a network.
final class DemoSource: PlaylistProviding, Searching, StreamResolving, RecommendationProviding, TrendingSearchProviding {
    let source: Source
    let capabilities: SourceCapabilities = [.playlists, .search, .lyrics]
    private let catalog: DemoCatalog

    init(source: Source, catalog: DemoCatalog) {
        self.source = source
        self.catalog = catalog
    }

    func connectionStatus() async -> ConnectionStatus {
        source.kind == .local ? .connected(account: nil) : .connected(account: "Razu Demo")
    }

    func playlists() async throws -> [RemotePlaylist] {
        catalog.playlists(for: source.kind).map { RemotePlaylist(remoteID: $0.id, name: $0.name, trackCount: $0.tracks.count, artworkURL: DemoCatalog.cover($0.name)) }
    }

    func tracks(inPlaylist remoteID: String) async throws -> [RemoteTrack] {
        catalog.playlists(for: source.kind).first { $0.id == remoteID }?.tracks ?? []
    }

    func search(_ query: String, limit: Int) async throws -> [RemoteTrack] {
        let matches = catalog.tracks(for: source.kind).filter { "\($0.title) \($0.artist)".localizedStandardContains(query) }
        return Array(matches.prefix(limit))
    }

    func playableAsset(for remoteID: String, quality: QualityPreference) async throws -> PlayableAsset {
        throw SourceError.restricted
    }

    func recommendations() async throws -> [Recommendation] {
        switch source.kind {
        case .netease:
            catalog.tracks(for: .netease).prefix(8).map {
                Recommendation(remoteID: $0.remoteID, title: $0.title, subtitle: $0.artist, artworkURL: $0.artworkURL, kind: .track($0))
            }
        case .appleMusic:
            catalog.playlists(for: .appleMusic).map {
                Recommendation(remoteID: $0.id, title: $0.name, subtitle: "Apple Music", artworkURL: DemoCatalog.cover($0.name), kind: .playlist)
            }
        case .local:
            []
        }
    }

    func tracks(in recommendation: Recommendation) async throws -> [RemoteTrack] {
        try await tracks(inPlaylist: recommendation.remoteID)
    }

    func trendingSearches() async throws -> [String] {
        source.kind == .netease ? ["夜航", "海盐汽水", "Glass Harbor", "北岸", "慢车", "雨季来信", "Neon Tides", "云层之上"] : []
    }
}

/// The demo world: made-up artists and songs, with generated covers.
struct DemoCatalog: Sendable {
    struct DemoPlaylist: Sendable {
        var id: String
        var name: String
        var tracks: [RemoteTrack]
    }

    static func cover(_ name: String) -> URL {
        URL(string: "razu-demo://cover/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")!
    }

    private static let songs: [(String, String, String, TimeInterval)] = [
        ("晚风慢递", "林间信号", "晚风慢递", 221),
        ("Glass Harbor", "Maya Ren", "Low Tide", 198),
        ("夜航", "北岸", "夜航", 247),
        ("Paper Planets", "Coastline Radio", "Paper Planets", 183),
        ("海盐汽水", "夏夜电台", "海盐汽水", 205),
        ("Afterglow Avenue", "Maya Ren", "Low Tide", 232),
        ("雨季来信", "林间信号", "晚风慢递", 264),
        ("Neon Tides", "Coastline Radio", "Paper Planets", 211),
        ("慢车", "北岸", "夜航", 239),
        ("Satellite Hearts", "Juniper & Co.", "Orbit", 196),
        ("云层之上", "夏夜电台", "海盐汽水", 252),
        ("Saltwater Letters", "Juniper & Co.", "Orbit", 207),
    ]

    func tracks(for kind: SourceKind) -> [RemoteTrack] {
        Self.songs.enumerated().compactMap { index, song in
            // NetEase has everything; Apple Music has most; local has a few lossless files.
            if kind == .appleMusic, index % 4 == 3 { return nil }
            if kind == .local, index % 3 != 0 { return nil }
            let (title, artist, album, duration) = song
            return RemoteTrack(
                remoteID: "\(kind.rawValue)-\(index)",
                title: title,
                artist: artist,
                album: album,
                duration: duration + (kind == .appleMusic ? 1 : 0),
                artworkURL: Self.cover(album),
                quality: AudioQuality(tier: kind == .local ? .hiRes : .lossless, isSpatial: kind == .appleMusic && index.isMultiple(of: 5)),
                format: kind == .appleMusic ? "ALAC" : "FLAC",
                availability: .playable
            )
        }
    }

    func playlists(for kind: SourceKind) -> [DemoPlaylist] {
        let tracks = tracks(for: kind)
        switch kind {
        case .netease:
            return [
                DemoPlaylist(id: "ne-liked", name: "我喜欢的音乐", tracks: tracks),
                DemoPlaylist(id: "ne-night", name: "深夜写代码", tracks: Array(tracks.suffix(6))),
            ]
        case .appleMusic:
            return [
                DemoPlaylist(id: "am-chill", name: "周末慢下来", tracks: Array(tracks.prefix(5))),
                DemoPlaylist(id: "am-drive", name: "开车听", tracks: Array(tracks.suffix(4))),
                DemoPlaylist(id: "am-focus", name: "专注时刻", tracks: Array(tracks.dropFirst(2).prefix(5))),
            ]
        case .local:
            return []
        }
    }
}
