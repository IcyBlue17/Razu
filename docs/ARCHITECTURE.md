# Architecture

## Data model: one song, many sources

```
Source ──< TrackVariant >── Track ──< PlaylistEntry >── Playlist
```

- **Source**: a configured connector (kind, display name, global priority, enabled).
  Secrets live in the Keychain under `credentialKey`, never in the database.
- **Track**: a logical song with no source. `matchKey` (normalised title + primary
  artist) and `isrc` find the same song on another source.
- **TrackVariant**: one track on one source (`remoteID`, quality, availability,
  `matchConfidence`). Unique per `(sourceID, remoteID)`.
- **Playlist**: `.mirrored` (a copy of an account playlist, `syncMode` `.pull` or
  `.twoWay`) or `.razu` (owned by Razu; any mix of sources). An optional
  `SourcePolicy` overrides the global source order for that playlist.
- **PlaylistEntry**: a row. `position` is a fractional index, so moves write one row.
  `pinnedVariantID` is the per-song source choice; `nil` means automatic.

## Choosing what plays

`VariantResolver` ranks a track's variants:

1. the pinned variant,
2. the playlist's `SourcePolicy`,
3. global source priority,
4. match confidence, then quality for the current `QualityPreference`.

Unavailable variants and disabled sources drop out. `PlayerController` tries the
ranked list in order and moves to the next variant when one fails, including when a
stream dies mid-song.

## Sync

`PlaylistSynchronizer` mirrors a remote playlist. Each remote song is linked to an
existing variant, or matched to an existing track (ISRC first, then `matchKey` with a
duration check), or becomes a new track. Rows that survive a resync keep their id,
so pins on mirrored playlists stick. `LibraryStore.detachPlaylist` turns a mirror
into an independent Razu playlist.

## Playback

Two engines behind `PlaybackEngine`: `AVPlayerEngine` (`AVQueuePlayer`, for NetEase
and local URLs; EQ hooks go here later) and `MusicKitEngine`
(`ApplicationMusicPlayer`, DRM audio, no EQ). The connector's `PlayableAsset`
decides which engine plays a song.
