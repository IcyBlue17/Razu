# Razu: working notes

- UIKit only. Do not add SwiftUI unless there is no UIKit way.
- Nobody runs Xcode locally. Verify through CI: Linux `swift test` for packages,
  macOS job for the app. Never commit the generated `.xcodeproj` or `App/Info.plist`.
- Keep logic in `Packages/RazuKit`, in the smallest fitting module. Anything that is
  not UIKit/AVFoundation/MusicKit must build on Linux; wrap Apple-only files in
  `#if os(iOS)` or `#if canImport(...)`.
- Prefer existing libraries (GRDB, KeychainAccess, …) over hand-rolled code.
- Swift 6 language mode, strict concurrency. Models are `Sendable` value types;
  UI and playback are `@MainActor`.
- Tests use Swift Testing (`import Testing`). Network code goes through
  `HTTPTransport` so tests use stubs.
- Style is enforced by `.swiftformat` and `.swiftlint.yml`.
- Personal use only, never App Store: private APIs (amp-api, NeteaseCloudMusicApi) are fine.
