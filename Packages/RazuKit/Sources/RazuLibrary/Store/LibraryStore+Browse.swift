import Foundation
import GRDB
import RazuCore

/// A track with all its variants, for screens that aren't tied to a playlist.
public struct LibraryTrack: Identifiable, Hashable, Sendable {
    public var track: Track
    public var variants: [TrackVariant]

    public var id: Track.ID { track.id }

    public init(track: Track, variants: [TrackVariant]) {
        self.track = track
        self.variants = variants
    }

    /// The first variant's artwork; variants of one song share a cover in practice.
    public var artworkURL: URL? {
        variants.lazy.compactMap(\.artworkURL).first
    }
}

public struct AlbumSummary: Identifiable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var trackCount: Int
    public var artworkURL: URL?

    public var id: String { "\(title)\u{1F}\(artist)" }
}

public struct ArtistSummary: Identifiable, Hashable, Sendable {
    public var name: String
    public var trackCount: Int
    public var artworkURL: URL?

    public var id: String { name }
}

/// What "continue listening" shows.
public struct RecentPlay: Hashable, Sendable {
    public var event: PlayEvent
    public var track: LibraryTrack
    public var playlist: Playlist?
}

extension LibraryStore {
    public enum TrackOrder: String, Sendable, CaseIterable {
        case recentlyAdded
        case title
        case artist
    }

    // MARK: Tracks

    public func tracks(order: TrackOrder = .recentlyAdded, limit: Int? = nil) async throws -> [LibraryTrack] {
        try await writer.read { db in
            var request = Track.all()
            switch order {
            case .recentlyAdded: request = request.order(Columns.addedAt.desc)
            case .title: request = request.order(Columns.title.collating(.localizedCaseInsensitiveCompare))
            case .artist: request = request.order(Columns.artist.collating(.localizedCaseInsensitiveCompare), Columns.title)
            }
            if let limit { request = request.limit(limit) }
            return try Self.withVariants(request.fetchAll(db), in: db)
        }
    }

    public func observeTracks(order: TrackOrder = .recentlyAdded) -> AsyncValueObservation<[LibraryTrack]> {
        ValueObservation
            .tracking { db in
                let ordering: any SQLOrderingTerm = order == .title ? Columns.title : Columns.addedAt.desc
                let tracks = try Track.order(ordering).fetchAll(db)
                return try Self.withVariants(tracks, in: db)
            }
            .values(in: writer)
    }

    public func tracks(album: String, artist: String) async throws -> [LibraryTrack] {
        try await writer.read { db in
            let tracks = try Track
                .filter(Columns.album == album && Columns.artist == artist)
                .order(Columns.title)
                .fetchAll(db)
            return try Self.withVariants(tracks, in: db)
        }
    }

    public func tracks(artist: String) async throws -> [LibraryTrack] {
        try await writer.read { db in
            let tracks = try Track.filter(Columns.artist == artist).order(Columns.album, Columns.title).fetchAll(db)
            return try Self.withVariants(tracks, in: db)
        }
    }

    // MARK: Albums and artists

    public func albums() async throws -> [AlbumSummary] {
        try await writer.read { db in
            let tracks = try Track.filter(Columns.album != nil).fetchAll(db)
            let artwork = try Self.artworkByTrack(tracks.map(\.id), in: db)
            let groups = Dictionary(grouping: tracks) { AlbumKey(title: $0.album ?? "", artist: $0.artist) }
            return groups
                .map { key, tracks in
                    AlbumSummary(
                        title: key.title,
                        artist: key.artist,
                        trackCount: tracks.count,
                        artworkURL: tracks.lazy.compactMap { artwork[$0.id] }.first
                    )
                }
                .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        }
    }

    public func artists() async throws -> [ArtistSummary] {
        try await writer.read { db in
            let tracks = try Track.fetchAll(db)
            let artwork = try Self.artworkByTrack(tracks.map(\.id), in: db)
            return Dictionary(grouping: tracks, by: \.artist)
                .map { name, tracks in
                    ArtistSummary(name: name, trackCount: tracks.count, artworkURL: tracks.lazy.compactMap { artwork[$0.id] }.first)
                }
                .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        }
    }

    // MARK: Preferences

    /// Uses `variantID` for this song everywhere a playlist row doesn't pin something else.
    public func setPreferredVariant(_ variantID: TrackVariant.ID?, for trackID: Track.ID) async throws {
        try await writer.write { db in
            guard var track = try Track.fetchOne(db, id: trackID) else { throw SourceError.notFound }
            track.preferredVariantID = variantID
            try track.update(db)
        }
    }

    public func setLiked(_ liked: Bool, for trackID: Track.ID) async throws {
        try await writer.write { db in
            guard var track = try Track.fetchOne(db, id: trackID) else { throw SourceError.notFound }
            track.isLiked = liked
            try track.update(db)
        }
    }

    public func playlist(_ id: Playlist.ID) async throws -> Playlist? {
        try await writer.read { db in try Playlist.fetchOne(db, id: id) }
    }

    // MARK: History

    public func recordPlay(of trackID: Track.ID, from playlistID: Playlist.ID?) async throws {
        try await writer.write { db in
            try PlayEvent(trackID: trackID, playlistID: playlistID).insert(db)
        }
    }

    public func lastPlay() async throws -> RecentPlay? {
        try await writer.read { db in
            guard let event = try PlayEvent.order(Columns.playedAt.desc).fetchOne(db),
                  let track = try Track.fetchOne(db, id: event.trackID)
            else { return nil }
            let playlist = try event.playlistID.flatMap { try Playlist.fetchOne(db, id: $0) }
            let libraryTrack = try Self.withVariants([track], in: db)[0]
            return RecentPlay(event: event, track: libraryTrack, playlist: playlist)
        }
    }

    // MARK: Helpers

    static func withVariants(_ tracks: [Track], in db: Database) throws -> [LibraryTrack] {
        let variants = try TrackVariant.filter(tracks.map(\.id).contains(Columns.trackID)).fetchAll(db)
        let byTrack = Dictionary(grouping: variants, by: \.trackID)
        return tracks.map { LibraryTrack(track: $0, variants: byTrack[$0.id] ?? []) }
    }

    static func artworkByTrack(_ ids: [Track.ID], in db: Database) throws -> [Track.ID: URL] {
        let variants = try TrackVariant
            .filter(ids.contains(Columns.trackID) && Column("artworkURL") != nil)
            .fetchAll(db)
        var result: [Track.ID: URL] = [:]
        for variant in variants where result[variant.trackID] == nil {
            result[variant.trackID] = variant.artworkURL
        }
        return result
    }
}

private struct AlbumKey: Hashable {
    var title: String
    var artist: String
}
