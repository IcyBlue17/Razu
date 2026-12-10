/// Decides which variant of a track to play.
///
/// The order is:
/// 1. the variant pinned on the playlist entry,
/// 2. the playlist's `SourcePolicy`,
/// 3. the global source priority,
/// 4. within a source, the best quality for the current preference.
///
/// The result is a ranked list rather than a single answer, so playback can fall
/// back to the next candidate when one fails to load.
public struct VariantResolver: Sendable {
    public struct Context: Sendable {
        public var sources: [Source]
        public var policy: SourcePolicy?
        public var quality: QualityPreference

        public init(sources: [Source], policy: SourcePolicy? = nil, quality: QualityPreference = .best) {
            self.sources = sources
            self.policy = policy
            self.quality = policy?.quality ?? quality
        }
    }

    public init() {}

    public func candidates(
        for variants: [TrackVariant],
        pinned pinnedID: TrackVariant.ID?,
        in context: Context
    ) -> [TrackVariant] {
        let enabled = Dictionary(
            uniqueKeysWithValues: context.sources.filter(\.isEnabled).map { ($0.id, $0) }
        )
        let rank = sourceRank(in: context)

        var ranked = variants
            .filter { enabled[$0.sourceID] != nil && $0.availability.canPlay }
            .filter { rank[$0.sourceID] != nil }
            .sorted { lhs, rhs in
                let lhsRank = rank[lhs.sourceID]!
                let rhsRank = rank[rhs.sourceID]!
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return prefers(lhs, over: rhs, quality: context.quality)
            }

        if let pinnedID, let pinned = variants.first(where: { $0.id == pinnedID }) {
            ranked.removeAll { $0.id == pinnedID }
            ranked.insert(pinned, at: 0)
        }
        return ranked
    }

    /// Source id → rank (lower plays first). Sources missing from the map are excluded.
    private func sourceRank(in context: Context) -> [Source.ID: Int] {
        let global = context.sources
            .filter(\.isEnabled)
            .sorted { ($0.priority, $0.displayName) < ($1.priority, $1.displayName) }
            .map(\.id)

        guard let policy = context.policy else {
            return Dictionary(uniqueKeysWithValues: global.enumerated().map { ($1, $0) })
        }

        var order: [Source.ID] = []
        for id in policy.preferredSources where global.contains(id) && !order.contains(id) {
            order.append(id)
        }
        if policy.allowsFallback {
            order += global.filter { !order.contains($0) }
        }
        return Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
    }

    private func prefers(_ lhs: TrackVariant, over rhs: TrackVariant, quality: QualityPreference) -> Bool {
        if lhs.matchConfidence != rhs.matchConfidence {
            return lhs.matchConfidence > rhs.matchConfidence
        }
        let lhsQuality = lhs.quality ?? AudioQuality(tier: .standard)
        let rhsQuality = rhs.quality ?? AudioQuality(tier: .standard)
        switch quality {
        case .best:
            return lhsQuality > rhsQuality
        case .balanced:
            let target = AudioQuality.Tier.high
            return abs(lhsQuality.tier.rawValue - target.rawValue) < abs(rhsQuality.tier.rawValue - target.rawValue)
        case .dataSaver:
            return lhsQuality < rhsQuality
        }
    }
}
