#if os(iOS)
import Foundation
import RazuCore
import RazuLibrary
import RazuPlayback

/// One song row on any list screen: a playlist entry, or a library track.
struct TrackRow: Identifiable, Hashable {
    var track: Track
    var variants: [TrackVariant]
    /// Present when the row belongs to a playlist.
    var entry: PlaylistEntry?

    var id: String {
        entry?.id.rawValue ?? track.id.rawValue
    }

    /// The row's pin, else the song's app-wide preference.
    var pin: TrackVariant.ID? {
        entry?.pinnedVariantID ?? track.preferredVariantID
    }

    var artworkURL: URL? {
        variants.lazy.compactMap(\.artworkURL).first
    }

    init(_ item: PlaylistItem) {
        track = item.track
        variants = item.variants
        entry = item.entry
    }

    init(_ libraryTrack: LibraryTrack) {
        track = libraryTrack.track
        variants = libraryTrack.variants
        entry = nil
    }

    func candidates(sources: [Source], policy: SourcePolicy?, quality: QualityPreference) -> [TrackVariant] {
        VariantResolver().candidates(for: variants, pinned: pin, in: .init(sources: sources, policy: policy, quality: quality))
    }

    func queueItem(sources: [Source], policy: SourcePolicy?, quality: QualityPreference) -> QueueItem {
        QueueItem(track: track, candidates: candidates(sources: sources, policy: policy, quality: quality))
    }
}

#endif
