#if os(iOS)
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
    public let credentials: any CredentialStore
    /// Rebuilds connectors after sources are added or edited.
    public let reloadSources: @MainActor () async -> Void

    public init(
        store: LibraryStore,
        synchronizer: PlaylistSynchronizer,
        registry: SourceRegistry,
        player: PlayerController,
        credentials: any CredentialStore,
        reloadSources: @escaping @MainActor () async -> Void
    ) {
        self.store = store
        self.synchronizer = synchronizer
        self.registry = registry
        self.player = player
        self.credentials = credentials
        self.reloadSources = reloadSources
    }
}
#endif
