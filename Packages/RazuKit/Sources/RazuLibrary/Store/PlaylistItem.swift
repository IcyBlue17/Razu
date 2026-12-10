import RazuCore

/// A playlist row with everything the UI and playback need to show and play it.
public struct PlaylistItem: Identifiable, Hashable, Sendable {
    public var entry: PlaylistEntry
    public var track: Track
    /// Every known variant of the track, in no particular order.
    public var variants: [TrackVariant]

    public var id: PlaylistEntry.ID {
        entry.id
    }

    public var pinnedVariant: TrackVariant? {
        entry.pinnedVariantID.flatMap { id in variants.first { $0.id == id } }
    }

    /// The row's pin, else the track's app-wide preference. Feed this to `VariantResolver`.
    public var effectivePin: TrackVariant.ID? {
        entry.pinnedVariantID ?? track.preferredVariantID
    }

    public init(entry: PlaylistEntry, track: Track, variants: [TrackVariant]) {
        self.entry = entry
        self.track = track
        self.variants = variants
    }
}
