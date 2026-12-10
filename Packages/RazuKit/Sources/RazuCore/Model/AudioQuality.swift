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
    /// Dolby Atmos or another spatial mix is available.
    public var isSpatial: Bool

    public init(tier: Tier, bitrateKbps: Int? = nil, isSpatial: Bool = false) {
        self.tier = tier
        self.bitrateKbps = bitrateKbps
        self.isSpatial = isSpatial
    }

    public static func < (lhs: AudioQuality, rhs: AudioQuality) -> Bool {
        if lhs.tier != rhs.tier {
            return lhs.tier < rhs.tier
        }
        return (lhs.bitrateKbps ?? 0) < (rhs.bitrateKbps ?? 0)
    }
}

extension AudioQuality {
    /// A short label for menus, e.g. "无损" or "320 kbps".
    public var label: String {
        var parts: [String] = []
        switch tier {
        case .hiRes: parts.append("Hi-Res 无损")
        case .lossless: parts.append("无损")
        case .high, .standard, .low:
            if let bitrateKbps {
                parts.append("\(bitrateKbps) kbps")
            } else {
                parts.append(tier == .high ? "高品质" : "标准")
            }
        }
        if isSpatial {
            parts.append("杜比全景声")
        }
        return parts.joined(separator: " · ")
    }
}

/// What the user prefers when several qualities are available.
public enum QualityPreference: String, Codable, Sendable, CaseIterable {
    case best
    case balanced
    case dataSaver
}
