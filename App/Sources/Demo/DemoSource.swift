import Foundation
import RazuCore

/// A pretend source with fixed songs, playlists and recommendations, used with `-RazuDemo YES`
/// so screenshots and UI tests run without accounts or a network.
final class DemoSource: PlaylistProviding, Searching, StreamResolving, RecommendationProviding, TrendingSearchProviding,
    LyricsProviding {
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
        catalog.playlists(for: source.kind).map { RemotePlaylist(
            remoteID: $0.id,
            name: $0.name,
            trackCount: $0.tracks.count,
            artworkURL: DemoCatalog.cover($0.name)
        ) }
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
                Recommendation(
                    remoteID: $0.id,
                    title: $0.name,
                    subtitle: "Apple Music",
                    artworkURL: DemoCatalog.cover($0.name),
                    kind: .playlist
                )
            }
        case .local:
            []
        }
    }

    func tracks(in recommendation: Recommendation) async throws -> [RemoteTrack] {
        try await tracks(inPlaylist: recommendation.remoteID)
    }

    func lyrics(for remoteID: String) async throws -> Lyrics? {
        let lines = [
            ("风把路灯一盏一盏点亮", "The wind lights the street lamps one by one"),
            ("我把没说完的话折成纸船", "I fold the unsaid words into paper boats"),
            ("顺着晚高峰慢慢漂远", "Drifting slowly with the evening rush"),
            ("你在城市另一边", "You're on the other side of the city"),
            ("听同一首歌", "Listening to the same song"),
            ("等同一班车", "Waiting for the same train"),
        ]
        return Lyrics(
            lines: lines.enumerated().map { index, line in
                Lyrics.Line(start: TimeInterval(index * 6), text: line.0, translation: line.1)
            },
            timing: .line
        )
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

    private struct Song {
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval

        init(_ title: String, _ artist: String, _ album: String, _ duration: TimeInterval) {
            self.title = title
            self.artist = artist
            self.album = album
            self.duration = duration
        }
    }

    private static let songs: [Song] = [
        Song("晚风慢递", "林间信号", "晚风慢递", 221),
        Song("Glass Harbor", "Maya Ren", "Low Tide", 198),
        Song("夜航", "北岸", "夜航", 247),
        Song("Paper Planets", "Coastline Radio", "Paper Planets", 183),
        Song("海盐汽水", "夏夜电台", "海盐汽水", 205),
        Song("Afterglow Avenue", "Maya Ren", "Low Tide", 232),
        Song("雨季来信", "林间信号", "晚风慢递", 264),
        Song("Neon Tides", "Coastline Radio", "Paper Planets", 211),
        Song("慢车", "北岸", "夜航", 239),
        Song("Satellite Hearts", "Juniper & Co.", "Orbit", 196),
        Song("云层之上", "夏夜电台", "海盐汽水", 252),
        Song("Saltwater Letters", "Juniper & Co.", "Orbit", 207),
    ]

    func tracks(for kind: SourceKind) -> [RemoteTrack] {
        Self.songs.enumerated().compactMap { index, song in
            // NetEase has everything; Apple Music has most; local has a few lossless files.
            if kind == .appleMusic, index % 4 == 3 {
                return nil
            }
            if kind == .local, index % 3 != 0 {
                return nil
            }
            return RemoteTrack(
                remoteID: "\(kind.rawValue)-\(index)",
                title: song.title,
                artist: song.artist,
                album: song.album,
                duration: song.duration + (kind == .appleMusic ? 1 : 0),
                artworkURL: Self.cover(song.album),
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
