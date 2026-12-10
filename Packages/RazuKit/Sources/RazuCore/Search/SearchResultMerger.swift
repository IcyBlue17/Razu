import Foundation

/// One search result from one source.
public struct SearchHit: Hashable, Sendable {
    public var source: Source
    public var track: RemoteTrack
    /// Position in that source's own result list (0 = its best match).
    public var rank: Int

    public init(source: Source, track: RemoteTrack, rank: Int) {
        self.source = source
        self.track = track
        self.rank = rank
    }
}

/// The same song found on one or more sources, shown as one row.
public struct MergedSearchResult: Identifiable, Hashable, Sendable {
    /// The version to play by default (highest-priority source).
    public var primary: SearchHit
    /// The same song on other sources, in priority order.
    public var alternatives: [SearchHit]

    public var id: String {
        "\(primary.source.id)/\(primary.track.remoteID)"
    }

    public var all: [SearchHit] {
        [primary] + alternatives
    }
}

/// Merges per-source search results into one list.
///
/// Two hits merge when their normalised title and artist match and their durations are
/// within `durationTolerance`. Titles that name a version (Live, Remix, 伴奏…) never merge,
/// because sources label versions too inconsistently to trust.
public struct SearchResultMerger: Sendable {
    public var durationTolerance: TimeInterval

    public init(durationTolerance: TimeInterval = 2) {
        self.durationTolerance = durationTolerance
    }

    static let versionMarkers = [
        "live", "remix", "伴奏", "instrumental", "acoustic", "demo", "cover", "karaoke", "现场", "翻唱", "remaster",
    ]

    public func merge(_ hits: [SearchHit]) -> [MergedSearchResult] {
        var groups: [[SearchHit]] = []

        for hit in hits.sorted(by: Self.precedes) {
            if Self.namesVersion(hit.track.title) {
                groups.append([hit])
                continue
            }
            if let index = groups.firstIndex(where: { mergeable($0[0], hit) && !$0.contains { $0.source.id == hit.source.id } }) {
                groups[index].append(hit)
            } else {
                groups.append([hit])
            }
        }

        return groups.map { group in
            let ordered = group.sorted { ($0.source.priority, $0.rank) < ($1.source.priority, $1.rank) }
            return MergedSearchResult(primary: ordered[0], alternatives: Array(ordered.dropFirst()))
        }
    }

    private func mergeable(_ lhs: SearchHit, _ rhs: SearchHit) -> Bool {
        guard !Self.namesVersion(lhs.track.title), lhs.track.matchKey == rhs.track.matchKey else { return false }
        guard let left = lhs.track.duration, let right = rhs.track.duration else { return true }
        return abs(left - right) <= durationTolerance
    }

    /// Better-ranked results first; ties go to the higher-priority source.
    private static func precedes(_ lhs: SearchHit, _ rhs: SearchHit) -> Bool {
        (lhs.rank, lhs.source.priority) < (rhs.rank, rhs.source.priority)
    }

    static func namesVersion(_ title: String) -> Bool {
        let lowered = title.lowercased()
        return versionMarkers.contains { lowered.contains($0) }
    }
}
