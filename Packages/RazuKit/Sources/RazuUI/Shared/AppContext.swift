#if os(iOS)
import Foundation
import RazuCore
import RazuLibrary
import RazuPlayback

/// Everything a screen may need, handed down from the app's composition root.
@MainActor
public struct AppContext {
    public let store: LibraryStore
    public let synchronizer: PlaylistSynchronizer
    public let registry: SourceRegistry
    public let player: PlayerController
    public let audioSession: AudioSessionController
    public let credentials: any CredentialStore
    public let preferences: AppPreferences
    public let sleepTimer: SleepTimer
    /// Demo data (`-RazuDemo`): fake network answers where a screen would otherwise wait.
    public let isDemo: Bool
    /// Rebuilds connectors after sources are added or edited.
    public let reloadSources: @MainActor () async -> Void

    public init(
        store: LibraryStore,
        synchronizer: PlaylistSynchronizer,
        registry: SourceRegistry,
        player: PlayerController,
        audioSession: AudioSessionController,
        credentials: any CredentialStore,
        preferences: AppPreferences,
        isDemo: Bool = false,
        reloadSources: @escaping @MainActor () async -> Void
    ) {
        self.store = store
        self.synchronizer = synchronizer
        self.registry = registry
        self.player = player
        self.audioSession = audioSession
        self.credentials = credentials
        self.preferences = preferences
        sleepTimer = SleepTimer(player: player)
        self.isDemo = isDemo
        self.reloadSources = reloadSources
    }

    /// The configured sources in priority order.
    func sources() async -> [Source] {
        await (try? store.sources()) ?? []
    }

    /// Call after adding, editing or removing a source: rebuilds connectors and tells
    /// screens that show per-source content (Home, Search) to refresh.
    func sourcesDidChange() async {
        await reloadSources()
    }
}

extension Notification.Name {
    /// Posted by the composition root after connectors are rebuilt.
    public static let razuSourcesDidChange = Notification.Name("RazuSourcesDidChange")
}
#endif
