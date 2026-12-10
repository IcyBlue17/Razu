import Foundation
import GRDB
import RazuCore

/// Turns a `RemoteTrack` into a stored `TrackVariant`, creating or reusing a `Track`.
struct TrackLinker {
    var matcher: TrackMatcher

    func link(_ remote: RemoteTrack, from sourceID: Source.ID, in db: Database) throws -> TrackVariant {
        if var variant = try TrackVariant
            .filter(Columns.sourceID == sourceID && Columns.remoteID == remote.remoteID)
            .fetchOne(db) {
            variant.quality = remote.quality ?? variant.quality
            variant.format = remote.format ?? variant.format
            variant.duration = remote.duration ?? variant.duration
            variant.availability = remote.availability
            variant.artworkURL = remote.artworkURL ?? variant.artworkURL
            variant.lastCheckedAt = .now
            try variant.update(db)
            try enrichTrack(variant.trackID, with: remote, in: db)
            return variant
        }

        let (trackID, confidence) = try matchOrCreateTrack(for: remote, in: db)
        let variant = TrackVariant(
            trackID: trackID,
            sourceID: sourceID,
            remoteID: remote.remoteID,
            quality: remote.quality,
            format: remote.format,
            duration: remote.duration,
            availability: remote.availability,
            matchConfidence: confidence,
            artworkURL: remote.artworkURL,
            lastCheckedAt: .now
        )
        try variant.insert(db)
        return variant
    }

    private func matchOrCreateTrack(for remote: RemoteTrack, in db: Database) throws -> (Track.ID, Double) {
        var condition = Columns.matchKey == remote.matchKey
        if let isrc = remote.isrc, !isrc.isEmpty {
            condition = condition || Columns.isrc == isrc
        }
        let candidates = try Track.filter(condition).fetchAll(db)

        if let match = matcher.bestMatch(for: remote, among: candidates) {
            try enrichTrack(match.track.id, with: remote, in: db)
            return (match.track.id, match.confidence)
        }

        let track = Track(
            title: remote.title,
            artist: remote.artist,
            album: remote.album,
            duration: remote.duration,
            isrc: remote.isrc
        )
        try track.insert(db)
        return (track.id, 1)
    }

    /// Fills metadata the track is missing (ISRC from Apple Music helps later matches).
    private func enrichTrack(_ id: Track.ID, with remote: RemoteTrack, in db: Database) throws {
        guard var track = try Track.fetchOne(db, id: id) else { return }
        let original = track
        if track.isrc == nil {
            track.isrc = remote.isrc
        }
        if track.album == nil {
            track.album = remote.album
        }
        if track.duration == nil {
            track.duration = remote.duration
        }
        if track != original {
            try track.update(db)
        }
    }
}
