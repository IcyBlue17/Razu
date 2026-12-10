import Foundation
import RazuCore

extension NetEaseDTO.Song {
    func remoteTrack(privilege: NetEaseDTO.Privilege?) -> RemoteTrack {
        let privilege = privilege ?? self.privilege
        return RemoteTrack(
            remoteID: String(id),
            title: name,
            artist: ar.compactMap(\.name).joined(separator: " / "),
            album: al?.name,
            duration: dt.map { TimeInterval($0) / 1000 },
            artworkURL: al?.picUrl,
            quality: privilege?.quality,
            availability: privilege?.availability ?? .unknown
        )
    }
}

extension NetEaseDTO.Privilege {
    var availability: Availability {
        if let st, st < 0 {
            return .unavailable
        }
        guard let pl else { return .unknown }
        return pl > 0 ? .playable : .restricted
    }

    var quality: AudioQuality? {
        let tier: AudioQuality.Tier? = switch maxBrLevel {
        case "hires", "jymaster", "sky", "jyeffect": .hiRes
        case "lossless": .lossless
        case "exhigh": .high
        case "higher", "standard": .standard
        default: maxbr.map(Self.tier(forBitrate:))
        }
        return tier.map { AudioQuality(tier: $0, bitrateKbps: maxbr.map { $0 / 1000 }) }
    }

    private static func tier(forBitrate bitrate: Int) -> AudioQuality.Tier {
        if bitrate >= 999_000 {
            return .lossless
        }
        if bitrate >= 320_000 {
            return .high
        }
        return .standard
    }
}

extension NetEaseDTO.Playlist {
    func remotePlaylist(ownerID: Int?) -> RemotePlaylist {
        RemotePlaylist(
            remoteID: String(id),
            name: name,
            trackCount: trackCount,
            artworkURL: coverImgUrl,
            isOwned: ownerID != nil && creator?.userId == ownerID
        )
    }
}

extension QualityPreference {
    /// The `level` parameter of `/song/url/v1`. The server falls back when the account can't get it.
    var neteaseLevel: String {
        switch self {
        case .best: "hires"
        case .balanced: "exhigh"
        case .dataSaver: "standard"
        }
    }
}
