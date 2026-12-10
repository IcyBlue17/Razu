import Foundation

/// Scores how likely a song seen on a source is an existing `Track`.
public struct TrackMatcher: Sendable {
    /// Durations further apart than this are treated as different recordings.
    public var durationTolerance: TimeInterval

    public init(durationTolerance: TimeInterval = 3) {
        self.durationTolerance = durationTolerance
    }

    /// A confidence between 0 and 1. ISRC equality is decisive; otherwise the
    /// normalised key must match and the durations must agree.
    public func confidence(_ candidate: RemoteTrack, against track: Track) -> Double {
        if let lhs = candidate.isrc, let rhs = track.isrc, !lhs.isEmpty {
            return lhs.caseInsensitiveCompare(rhs) == .orderedSame ? 1 : 0
        }
        guard candidate.matchKey == track.matchKey else { return 0 }

        switch (candidate.duration, track.duration) {
        case let (lhs?, rhs?):
            let delta = abs(lhs - rhs)
            guard delta <= durationTolerance else { return 0 }
            return 0.9 - 0.1 * (delta / durationTolerance)
        default:
            return 0.6
        }
    }

    /// The best-scoring track at or above `threshold`, if any.
    public func bestMatch(
        for candidate: RemoteTrack,
        among tracks: some Sequence<Track>,
        threshold: Double = 0.75
    ) -> (track: Track, confidence: Double)? {
        tracks
            .map { ($0, confidence(candidate, against: $0)) }
            .filter { $0.1 >= threshold }
            .max { $0.1 < $1.1 }
            .map { (track: $0.0, confidence: $0.1) }
    }
}
