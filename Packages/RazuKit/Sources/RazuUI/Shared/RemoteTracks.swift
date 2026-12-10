#if os(iOS)
import RazuCore
import RazuLibrary

/// Turns songs seen on a source (search results, recommendations) into library rows,
/// so they play, fall back and get the song menu exactly like library songs.
@MainActor
enum RemoteTracks {
    static func rows(_ remote: [RemoteTrack], from sourceID: Source.ID, store: LibraryStore) async throws -> [TrackRow] {
        var rows: [TrackRow] = []
        var seen: Set<Track.ID> = []
        for track in remote {
            let variant = try await store.ingest(track, from: sourceID)
            // A list can name the same song twice; rows are keyed by track, so keep one.
            guard seen.insert(variant.trackID).inserted, let saved = try await store.track(variant.trackID) else { continue }
            let variants = try await store.variants(of: saved.id)
            rows.append(TrackRow(LibraryTrack(track: saved, variants: variants)))
        }
        return rows
    }
}
#endif
