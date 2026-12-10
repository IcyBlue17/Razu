import Foundation
import GRDB
import RazuCore

/// Reads and edits the library. All writes are single transactions.
public struct LibraryStore: Sendable {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    private var writer: any DatabaseWriter {
        database.writer
    }
}

// MARK: - Sources

extension LibraryStore {
    public func sources() async throws -> [Source] {
        try await writer.read { db in
            try Source.order(Columns.priority).fetchAll(db)
        }
    }

    public func save(_ source: Source) async throws {
        try await writer.write { db in try source.save(db) }
    }

    public func deleteSource(_ id: Source.ID) async throws {
        _ = try await writer.write { db in try Source.deleteOne(db, id: id) }
    }

    /// Rewrites priorities so that `order` is the new global source order.
    public func reorderSources(_ order: [Source.ID]) async throws {
        try await writer.write { db in
            for (priority, id) in order.enumerated() {
                guard var source = try Source.fetchOne(db, id: id) else { continue }
                source.priority = priority
                try source.update(db)
            }
        }
    }
}

// MARK: - Playlists

extension LibraryStore {
    public func playlists() async throws -> [Playlist] {
        try await writer.read { db in
            try Playlist.order(Columns.name.collating(.localizedCaseInsensitiveCompare)).fetchAll(db)
        }
    }

    /// Emits the playlist list now and after every change.
    public func observePlaylists() -> AsyncValueObservation<[Playlist]> {
        ValueObservation
            .tracking { db in
                try Playlist.order(Columns.name.collating(.localizedCaseInsensitiveCompare)).fetchAll(db)
            }
            .values(in: writer)
    }

    @discardableResult
    public func createPlaylist(named name: String, policy: SourcePolicy? = nil) async throws -> Playlist {
        let playlist = Playlist(name: name, kind: .razu, sourcePolicy: policy)
        try await writer.write { db in try playlist.insert(db) }
        return playlist
    }

    public func renamePlaylist(_ id: Playlist.ID, to name: String) async throws {
        try await updatePlaylist(id) { $0.name = name }
    }

    public func setSourcePolicy(_ policy: SourcePolicy?, for id: Playlist.ID) async throws {
        try await updatePlaylist(id) { $0.sourcePolicy = policy }
    }

    public func deletePlaylist(_ id: Playlist.ID) async throws {
        _ = try await writer.write { db in try Playlist.deleteOne(db, id: id) }
    }

    /// Turns a mirrored playlist into an independent Razu playlist that sync no longer touches.
    public func detachPlaylist(_ id: Playlist.ID) async throws {
        try await updatePlaylist(id) { playlist in
            playlist.kind = .razu
            playlist.syncMode = .none
            playlist.originSourceID = nil
            playlist.remoteID = nil
        }
    }

    private func updatePlaylist(_ id: Playlist.ID, _ change: @escaping @Sendable (inout Playlist) -> Void) async throws {
        try await writer.write { db in
            guard var playlist = try Playlist.fetchOne(db, id: id) else { throw SourceError.notFound }
            change(&playlist)
            playlist.updatedAt = .now
            try playlist.update(db)
        }
    }
}

// MARK: - Entries

extension LibraryStore {
    public func items(in playlistID: Playlist.ID) async throws -> [PlaylistItem] {
        try await writer.read { db in try Self.fetchItems(db, playlistID: playlistID) }
    }

    public func observeItems(in playlistID: Playlist.ID) -> AsyncValueObservation<[PlaylistItem]> {
        ValueObservation
            .tracking { db in try Self.fetchItems(db, playlistID: playlistID) }
            .values(in: writer)
    }

    /// Appends tracks to the end of a playlist.
    public func append(_ trackIDs: [Track.ID], to playlistID: Playlist.ID) async throws {
        try await writer.write { db in
            var last = try PlaylistEntry
                .filter(Columns.playlistID == playlistID)
                .order(Columns.position.desc)
                .fetchOne(db)?
                .position
            for trackID in trackIDs {
                let position = FractionalIndex.after(last)
                try PlaylistEntry(playlistID: playlistID, trackID: trackID, position: position).insert(db)
                last = position
            }
            // Repeated appends lengthen keys; renumber once they get long.
            if let last, last.rawValue.count > 24 {
                let entries = try PlaylistEntry
                    .filter(Columns.playlistID == playlistID)
                    .order(Columns.position)
                    .fetchAll(db)
                _ = try Self.renumber(entries, in: db)
            }
            try Self.touch(db, playlistID)
        }
    }

    /// Moves one entry so it ends up at `index` in the playlist's order.
    ///
    /// Neighbours are read inside the same transaction, so a stale UI can't produce an
    /// invalid key; if neighbouring keys ever collide, the playlist is renumbered first.
    public func move(_ entryID: PlaylistEntry.ID, to index: Int) async throws {
        try await writer.write { db in
            guard var entry = try PlaylistEntry.fetchOne(db, id: entryID) else { throw SourceError.notFound }
            var others = try PlaylistEntry
                .filter(Columns.playlistID == entry.playlistID && Columns.id != entryID)
                .order(Columns.position, Columns.id)
                .fetchAll(db)
            let slot = min(max(index, 0), others.count)

            if !Self.isStrictlyAscending(others) {
                others = try Self.renumber(others, in: db)
            }
            let lower = slot > 0 ? others[slot - 1].position : nil
            let upper = slot < others.count ? others[slot].position : nil
            entry.position = .between(lower, upper)
            try entry.update(db)
            try Self.touch(db, entry.playlistID)
        }
    }

    static func isStrictlyAscending(_ entries: [PlaylistEntry]) -> Bool {
        zip(entries, entries.dropFirst()).allSatisfy { $0.position < $1.position }
    }

    static func renumber(_ entries: [PlaylistEntry], in db: Database) throws -> [PlaylistEntry] {
        let positions = FractionalIndex.evenlySpaced(count: entries.count)
        return try zip(entries, positions).map { entry, position in
            var entry = entry
            entry.position = position
            try entry.update(db)
            return entry
        }
    }

    public func removeEntries(_ ids: [PlaylistEntry.ID]) async throws {
        try await writer.write { db in
            let playlistIDs = try PlaylistEntry.filter(ids: ids).fetchAll(db).map(\.playlistID)
            try PlaylistEntry.deleteAll(db, ids: ids)
            for playlistID in Set(playlistIDs) {
                try Self.touch(db, playlistID)
            }
        }
    }

    /// Pins a variant for one row, or clears the pin with `nil` ("choose for me").
    public func pin(_ variantID: TrackVariant.ID?, for entryID: PlaylistEntry.ID) async throws {
        try await writer.write { db in
            guard var entry = try PlaylistEntry.fetchOne(db, id: entryID) else { throw SourceError.notFound }
            entry.pinnedVariantID = variantID
            try entry.update(db)
        }
    }

    static func fetchItems(_ db: Database, playlistID: Playlist.ID) throws -> [PlaylistItem] {
        let entries = try PlaylistEntry
            .filter(Columns.playlistID == playlistID)
            .order(Columns.position)
            .fetchAll(db)
        let trackIDs = Set(entries.map(\.trackID))
        let tracks = try Track.filter(ids: trackIDs).fetchAll(db)
        let variants = try TrackVariant.filter(trackIDs.contains(Columns.trackID)).fetchAll(db)

        let tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        let variantsByTrack = Dictionary(grouping: variants, by: \.trackID)

        return entries.compactMap { entry in
            tracksByID[entry.trackID].map { track in
                PlaylistItem(entry: entry, track: track, variants: variantsByTrack[track.id] ?? [])
            }
        }
    }

    static func touch(_ db: Database, _ playlistID: Playlist.ID) throws {
        try Playlist
            .filter(id: playlistID)
            .updateAll(db, Columns.updatedAt.set(to: Date.now))
    }
}

// MARK: - Tracks

extension LibraryStore {
    public func track(_ id: Track.ID) async throws -> Track? {
        try await writer.read { db in try Track.fetchOne(db, id: id) }
    }

    public func variants(of trackID: Track.ID) async throws -> [TrackVariant] {
        try await writer.read { db in
            try TrackVariant.filter(Columns.trackID == trackID).fetchAll(db)
        }
    }

    /// Records a song seen on a source, linking it to an existing track when it matches.
    @discardableResult
    public func ingest(
        _ remote: RemoteTrack,
        from sourceID: Source.ID,
        matcher: TrackMatcher = TrackMatcher()
    ) async throws -> TrackVariant {
        try await writer.write { db in
            try TrackLinker(matcher: matcher).link(remote, from: sourceID, in: db)
        }
    }

    /// Attaches a variant to a different track, for when automatic matching guessed wrong.
    public func relink(_ variantID: TrackVariant.ID, to trackID: Track.ID) async throws {
        try await writer.write { db in
            guard var variant = try TrackVariant.fetchOne(db, id: variantID) else { throw SourceError.notFound }
            variant.trackID = trackID
            variant.matchConfidence = 1
            try variant.update(db)
        }
    }
}
