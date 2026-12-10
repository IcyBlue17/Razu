/// How good a variant sounds, as far as the source tells us.
public struct AudioQuality: Hashable, Codable, Sendable, Comparable {
    public enum Tier: Int, Codable, Sendable, Comparable, CaseIterable {
        case low
        case standard
        case high
        case lossless
        case hiRes

        public static func < (lhs: Tier, rhs: Tier) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public var tier: Tier
    public var bitrateKbps: Int?

    public init(tier: Tier, bitrateKbps: Int? = nil) {
        self.tier = tier
        self.bitrateKbps = bitrateKbps
    }

    public static func < (lhs: AudioQuality, rhs: AudioQuality) -> Bool {
        if lhs.tier != rhs.tier {
            return lhs.tier < rhs.tier
        }
        return (lhs.bitrateKbps ?? 0) < (rhs.bitrateKbps ?? 0)
    }
}

/// What the user prefers when several qualities are available.
public enum QualityPreference: String, Codable, Sendable, CaseIterable {
    case best
    case balanced
    case dataSaver
}
