# Razu

A personal iOS music player that plays one library from many sources. UIKit, iOS 18+.
Not for the App Store.

v1 sources: **NetEase Cloud Music** (through your own NeteaseCloudMusicApi server),
**Apple Music** (MusicKit, plus the web player's private API for lyrics and motion artwork)
and **local files**.

## No Xcode needed locally

Everything runs on GitHub Actions (`.github/workflows/ci.yml`):

| Job | Runner | What it does |
| --- | --- | --- |
| Package tests | Linux | `swift test` for models, database, sync, lyrics and connectors |
| Lint | macOS | SwiftFormat (`--lint`) and SwiftLint |
| App | macOS | XcodeGen → build → UI test that captures screenshots → unsigned `.ipa` |

Screenshots and `Razu-unsigned.ipa` are attached to each run as artifacts. Sign and
install the IPA with SideStore, AltStore or Sideloadly.

## Layout

```
App/                 Composition root (AppDelegate, SceneDelegate, AppEnvironment)
UITests/             Screenshot test
Packages/RazuKit/    All logic, as small SPM modules
  RazuCore           Models, MusicSource protocols, matching, variant resolution, play queue
  RazuLibrary        GRDB database, LibraryStore, playlist sync
  RazuLyrics         LRC, NetEase yrc and Apple TTML parsers
  RazuNetEase        NetEase connector + QR login
  RazuAppleMusic     MusicKit connector + amp-api client
  RazuLocal          Files in the app's Documents folder
  RazuSecrets        Keychain credential store
  RazuPlayback       AVQueuePlayer / ApplicationMusicPlayer engines, audio session, Now Playing
  RazuUI             UIKit screens (placeholders until the UI design lands)
project.yml          XcodeGen spec; the .xcodeproj is generated, never committed
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the data model.
