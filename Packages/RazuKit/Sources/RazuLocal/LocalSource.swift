import Foundation
import RazuCore
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Audio files the user imported into Razu's Documents folder (Files app, AirDrop, Finder sharing).
///
/// `remoteID` is the file's path relative to the root folder, so ids survive app reinstalls
/// as long as the files do.
public final class LocalSource: StreamResolving {
    public let source: Source
    public let capabilities: SourceCapabilities = [.audioProcessing]
    public let root: URL

    public static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "alac", "flac", "wav", "aiff", "aif", "caf", "opus", "ogg"]

    public init(source: Source, root: URL) {
        self.source = source
        self.root = root.standardizedFileURL
    }

    public func connectionStatus() async -> ConnectionStatus {
        FileManager.default.fileExists(atPath: root.path) ? .connected(account: nil) : .unreachable(reason: "找不到音乐文件夹")
    }

    public func playableAsset(for remoteID: String, quality: QualityPreference) async throws -> PlayableAsset {
        let url = root.appendingPathComponent(remoteID)
        guard FileManager.default.fileExists(atPath: url.path) else { throw SourceError.notFound }
        return .url(url)
    }

    /// Every audio file under the root, with whatever metadata the file carries.
    public func scan() async throws -> [RemoteTrack] {
        var tracks: [RemoteTrack] = []
        for url in audioFiles() {
            tracks.append(await Self.metadata(for: url, remoteID: relativePath(of: url)))
        }
        return tracks
    }

    func audioFiles() -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return enumerator
            .compactMap { $0 as? URL }
            .filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.path < $1.path }
    }

    func relativePath(of url: URL) -> String {
        let path = url.standardizedFileURL.path
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : url.lastPathComponent
    }

    static func metadata(for url: URL, remoteID: String) async -> RemoteTrack {
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        var track = RemoteTrack(remoteID: remoteID, title: fallbackTitle, artist: "", availability: .playable)
        let isLossless = ["flac", "alac", "wav", "aiff", "aif"].contains(url.pathExtension.lowercased())
        track.quality = AudioQuality(tier: isLossless ? .lossless : .high)

        #if canImport(AVFoundation)
        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            track.duration = duration.seconds.isFinite ? duration.seconds : nil
        }
        if let items = try? await asset.load(.commonMetadata) {
            for item in items {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle: track.title = (try? await item.load(.stringValue)) ?? track.title
                case .commonKeyArtist: track.artist = (try? await item.load(.stringValue)) ?? track.artist
                case .commonKeyAlbumName: track.album = try? await item.load(.stringValue)
                default: break
                }
            }
        }
        #endif
        return track
    }
}
