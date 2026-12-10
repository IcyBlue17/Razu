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
    let preferences = AppPreferences()
    let nowPlaying: NowPlayingController
    let musicFolder: URL
    /// Demo mode swaps every connector for `DemoSource`.
    private let demoCatalog: DemoCatalog?
    private var lastRecordedItem: QueueItem.ID?
    private var resumeAfterInterruption = false

    private(set) lazy var context = AppContext(
        store: store,
        synchronizer: PlaylistSynchronizer(database: database),
        registry: registry,
        player: player,
        audioSession: audioSession,
        credentials: credentials,
        preferences: preferences,
        isDemo: demoCatalog != nil,
        reloadSources: { [weak self] in await self?.reloadSources() }
    )

    init(database: AppDatabase, credentials: any CredentialStore, musicFolder: URL, demoCatalog: DemoCatalog? = nil) {
        self.database = database
        store = LibraryStore(database: database)
        self.credentials = credentials
        self.musicFolder = musicFolder
        self.demoCatalog = demoCatalog
        player = PlayerController(registry: registry)
        nowPlaying = NowPlayingController(player: player)
        player.quality = preferences.streamingQuality

        // Now Playing owns `onChange`; chain play history after it.
        let updateNowPlaying = player.onChange
        player.onChange = { [weak self] in
            updateNowPlaying?()
            self?.recordPlayIfNeeded()
        }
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

    /// An in-memory library with made-up sources, for screenshots and UI tests.
    static func demo() throws -> AppEnvironment {
        try AppEnvironment(
            database: .inMemory(),
            credentials: InMemoryCredentialStore(),
            musicFolder: FileManager.default.temporaryDirectory,
            demoCatalog: DemoCatalog()
        )
    }

    func start() async {
        try? audioSession.activate()
        audioSession.onOldDeviceUnavailable = { [weak self] in self?.player.pause() }
        // Resume after a call only if music was playing when it started.
        audioSession.onInterruption = { [weak self] began in
            guard let self else { return }
            if began {
                resumeAfterInterruption = player.state == .playing
                player.pause()
            } else if resumeAfterInterruption {
                resumeAfterInterruption = false
                player.resume()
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
        NotificationCenter.default.post(name: .razuSourcesDidChange, object: nil)
    }

    private func makeConnector(for source: Source) -> any MusicSource {
        if let demoCatalog {
            return DemoSource(source: source, catalog: demoCatalog)
        }
        switch source.configuration {
        case let .netease(serverURL):
            return NetEaseSource(source: source, serverURL: serverURL, credentials: credentials, transport: URLSession.shared)
        case .appleMusic:
            return AppleMusicSource(source: source, credentials: credentials, transport: URLSession.shared)
        case .local:
            return LocalSource(source: source, root: musicFolder)
        }
    }

    /// Writes one history entry per song started, for "继续播放".
    private func recordPlayIfNeeded() {
        guard let current = player.queue.current, current.id != lastRecordedItem, player.state == .playing else { return }
        lastRecordedItem = current.id
        let playlistID = player.origin?.playlistID
        let store = store
        Task { try? await store.recordPlay(of: current.track.id, from: playlistID) }
    }

    // MARK: Demo data

    /// Fills the demo library through the real sync code, so screenshots show what users get.
    func seedDemo(empty: Bool) async {
        guard let demoCatalog, !empty else { return }
        let sources = [
            Source(
                kind: .netease,
                displayName: "网易云音乐",
                priority: 0,
                configuration: .netease(serverURL: URL(string: "http://192.168.1.10:3000")!)
            ),
            Source(kind: .appleMusic, displayName: "Apple Music", priority: 1, configuration: .appleMusic(storefront: "cn")),
            Source(kind: .local, displayName: "本机文件", priority: 2, configuration: .local),
        ]
        do {
            for source in sources {
                try await store.save(source)
            }
            await reloadSources()
            let synchronizer = PlaylistSynchronizer(database: database)
            for source in sources {
                guard let provider = registry[source.id] as? DemoSource else { continue }
                _ = try await synchronizer.syncAll(from: provider)
                for track in demoCatalog.tracks(for: source.kind) {
                    try await store.ingest(track, from: source.id)
                }
            }

            // A Razu playlist that mixes sources, the app's signature feature.
            let mixed = try await store.createPlaylist(named: "通勤混合")
            let tracks = try await store.tracks(order: .title)
            try await store.append(tracks.prefix(9).map(\.id), to: mixed.id)
            for track in tracks.prefix(4) {
                try await store.setLiked(true, for: track.id)
            }

            // Something to continue: the mixed playlist, a few songs in.
            let items = try await store.items(in: mixed.id)
            let queue = items.map { item in
                QueueItem(track: item.track, candidates: item.variants)
            }
            if queue.count > 2 {
                try await store.recordPlay(of: queue[2].track.id, from: mixed.id)
                player.prepare(queue, startingAt: 2, from: QueueOrigin(title: mixed.name, playlistID: mixed.id))
            }
        } catch {
            assertionFailure("Demo seeding failed: \(error)")
        }
    }
}
