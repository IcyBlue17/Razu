import Foundation
import RazuAppleMusic
import RazuCore
import RazuLibrary
import RazuLocal
import RazuNetEase
import RazuPlayback
import RazuSecrets
import RazuUI

/// The composition root: builds every long-lived object once and wires them together.
@MainActor
final class AppEnvironment {
    let database: AppDatabase
    let store: LibraryStore
    let registry = SourceRegistry()
    let credentials: any CredentialStore
    let player: PlayerController
    let audioSession = AudioSessionController()
    let nowPlaying: NowPlayingController
    let musicFolder: URL

    private(set) lazy var context = AppContext(
        store: store,
        synchronizer: PlaylistSynchronizer(database: database),
        registry: registry,
        player: player,
        credentials: credentials,
        reloadSources: { [weak self] in await self?.reloadSources() }
    )

    init(database: AppDatabase, credentials: any CredentialStore, musicFolder: URL) {
        self.database = database
        store = LibraryStore(database: database)
        self.credentials = credentials
        self.musicFolder = musicFolder
        player = PlayerController(registry: registry)
        nowPlaying = NowPlayingController(player: player)
    }

    static func live() throws -> AppEnvironment {
        let fileManager = FileManager.default
        let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let documents = try fileManager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try AppEnvironment(
            database: .onDisk(at: support.appendingPathComponent("Razu/library.sqlite")),
            credentials: KeychainCredentialStore(),
            musicFolder: documents
        )
    }

    func start() async {
        try? audioSession.activate()
        audioSession.onOldDeviceUnavailable = { [weak self] in self?.player.pause() }
        audioSession.onInterruption = { [weak self] began in
            if began {
                self?.player.pause()
            } else {
                self?.player.resume()
            }
        }
        await reloadSources()
    }

    /// Rebuilds the connector for every configured source.
    func reloadSources() async {
        let sources = await (try? store.sources()) ?? []
        for connector in registry.all where !sources.contains(where: { $0.id == connector.source.id }) {
            registry.unregister(connector.source.id)
        }
        for source in sources {
            registry.register(makeConnector(for: source))
        }
    }

    private func makeConnector(for source: Source) -> any MusicSource {
        switch source.configuration {
        case let .netease(serverURL):
            return NetEaseSource(source: source, serverURL: serverURL, credentials: credentials, transport: URLSession.shared)
        case .appleMusic:
            return AppleMusicSource(source: source, credentials: credentials, transport: URLSession.shared)
        case .local:
            return LocalSource(source: source, root: musicFolder)
        }
    }
}
