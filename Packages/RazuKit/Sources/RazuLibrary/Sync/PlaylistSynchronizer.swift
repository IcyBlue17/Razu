import Foundation
import GRDB
import RazuCore

/// Mirrors account playlists into the library.
///
/// The remote order is the truth for mirrored playlists. Rows that survive a sync keep
/// their identity, so a variant the user pinned on a mirrored playlist stays pinned.
public struct PlaylistSynchronizer: Sendable {
    private let database: AppDatabase
    private let matcher: TrackMatcher

    public init(database: AppDatabase, matcher: TrackMatcher = TrackMatcher()) {
        self.database = database
        self.matcher = matcher
    }

    /// Fetches and mirrors one remote playlist.
    @discardableResult
    public func sync(_ remote: RemotePlaylist, from provider: some PlaylistProviding) async throws -> Playlist {
        let tracks = try await provider.tracks(inPlaylist: remote.remoteID)
        let editable = remote.isOwned && provider is any PlaylistEditing
        return try await apply(remote, tracks: tracks, from: provider.source.id, editable: editable)
    }

    /// Mirrors every playlist an account exposes. Returns the mirrored playlists.
    @discardableResult
    public func syncAll(from provider: some PlaylistProviding) async throws -> [Playlist] {
        var mirrored: [Playlist] = []
        for remote in try await provider.playlists() {
            try await mirrored.append(sync(remote, from: provider))
        }
        return mirrored
    }

    /// Writes an already-fetched playlist. Separate from `sync` so it can be tested without a network.
    @discardableResult
    public func apply(
        _ remote: RemotePlaylist,
        tracks: [RemoteTrack],
        from sourceID: Source.ID,
        editable: Bool = false
    ) async throws -> Playlist {
        let linker = TrackLinker(matcher: matcher)
        return try await database.writer.write { db in
            var playlist = try Playlist
                .filter(Columns.originSourceID == sourceID && Columns.remoteID == remote.remoteID)
                .fetchOne(db)
                ?? Playlist(
                    name: remote.name,
                    kind: .mirrored,
                    originSourceID: sourceID,
                    remoteID: remote.remoteID,
                    syncMode: editable ? .twoWay : .pull
                )
            playlist.name = remote.name
            playlist.artworkURL = remote.artworkURL ?? playlist.artworkURL
            playlist.lastSyncedAt = .now
            playlist.updatedAt = .now
            try playlist.save(db)

            let trackIDs = try tracks.map { try linker.link($0, from: sourceID, in: db).trackID }
            try reconcileEntries(of: playlist.id, with: trackIDs, in: db)
            return playlist
        }
    }

    private func reconcileEntries(of playlistID: Playlist.ID, with trackIDs: [Track.ID], in db: Database) throws {
        let existing = try PlaylistEntry
            .filter(Columns.playlistID == playlistID)
            .order(Columns.position)
            .fetchAll(db)

        // Reuse rows per track in their current order; duplicates of a song pair up in sequence.
        var reusable = Dictionary(grouping: existing, by: \.trackID)
        let positions = FractionalIndex.evenlySpaced(count: trackIDs.count)

        for (trackID, position) in zip(trackIDs, positions) {
            if var entry = reusable[trackID]?.first {
                reusable[trackID]?.removeFirst()
                if entry.position != position {
                    entry.position = position
                    try entry.update(db)
                }
            } else {
                try PlaylistEntry(playlistID: playlistID, trackID: trackID, position: position).insert(db)
            }
        }

        let leftovers = reusable.values.flatMap(\.self).map(\.id)
        try PlaylistEntry.deleteAll(db, ids: leftovers)
    }
}
