import GRDB

enum Schema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "source") { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull()
                t.column("displayName", .text).notNull()
                t.column("priority", .integer).notNull()
                t.column("isEnabled", .boolean).notNull().defaults(to: true)
                t.column("configuration", .text).notNull()
                t.column("credentialKey", .text)
            }

            try db.create(table: "track") { t in
                t.primaryKey("id", .text)
                t.column("title", .text).notNull()
                t.column("artist", .text).notNull()
                t.column("album", .text)
                t.column("duration", .double)
                t.column("isrc", .text).indexed()
                t.column("matchKey", .text).notNull().indexed()
                // No FK: trackVariant references track, and SQLite can't add the cycle cleanly.
                t.column("preferredVariantID", .text)
                t.column("isLiked", .boolean).notNull().defaults(to: false)
                t.column("addedAt", .datetime).notNull()
            }

            try db.create(table: "trackVariant") { t in
                t.primaryKey("id", .text)
                t.column("trackID", .text).notNull().indexed()
                    .references("track", onDelete: .cascade)
                t.column("sourceID", .text).notNull()
                    .references("source", onDelete: .cascade)
                t.column("remoteID", .text).notNull()
                t.column("quality", .text)
                t.column("format", .text)
                t.column("duration", .double)
                t.column("availability", .text).notNull()
                t.column("matchConfidence", .double).notNull()
                t.column("artworkURL", .text)
                t.column("lastCheckedAt", .datetime)
                t.uniqueKey(["sourceID", "remoteID"])
            }

            try db.create(table: "playlist") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("originSourceID", .text)
                    .references("source", onDelete: .setNull)
                t.column("remoteID", .text)
                t.column("syncMode", .text).notNull()
                t.column("sourcePolicy", .text)
                t.column("artworkURL", .text)
                t.column("lastSyncedAt", .datetime)
                t.column("updatedAt", .datetime).notNull()
                t.uniqueKey(["originSourceID", "remoteID"])
            }

            try db.create(table: "playlistEntry") { t in
                t.primaryKey("id", .text)
                t.column("playlistID", .text).notNull()
                    .references("playlist", onDelete: .cascade)
                t.column("trackID", .text).notNull().indexed()
                    .references("track", onDelete: .cascade)
                t.column("position", .text).notNull()
                t.column("pinnedVariantID", .text)
                    .references("trackVariant", onDelete: .setNull)
                t.column("addedAt", .datetime).notNull()
            }
            try db.create(table: "playEvent") { t in
                t.primaryKey("id", .text)
                t.column("trackID", .text).notNull().indexed()
                    .references("track", onDelete: .cascade)
                t.column("playlistID", .text)
                    .references("playlist", onDelete: .setNull)
                t.column("playedAt", .datetime).notNull().indexed()
            }

            try db.create(index: "playlistEntry_on_playlistID_position", on: "playlistEntry", columns: ["playlistID", "position"])
        }

        return migrator
    }
}
