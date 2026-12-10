import RazuCore
@testable import RazuLibrary
import Testing

struct PlaylistSynchronizerTests {
    let database: AppDatabase
    let store: LibraryStore
    let synchronizer: PlaylistSynchronizer
    let netease = Source(kind: .netease, displayName: "NetEase", priority: 0, configuration: .local)
    let apple = Source(kind: .appleMusic, displayName: "Apple Music", priority: 1, configuration: .appleMusic(storefront: "cn"))

    init() async throws {
        database = try AppDatabase.inMemory()
        store = LibraryStore(database: database)
        synchronizer = PlaylistSynchronizer(database: database)
        try await store.save(netease)
        try await store.save(apple)
    }

    let remote = RemotePlaylist(remoteID: "pl1", name: "通勤")
    let songA = RemoteTrack(remoteID: "a", title: "晴天", artist: "周杰伦", duration: 269)
    let songB = RemoteTrack(remoteID: "b", title: "稻香", artist: "周杰伦", duration: 223)
    let songC = RemoteTrack(remoteID: "c", title: "七里香", artist: "周杰伦", duration: 299)

    @Test func mirrorsRemoteOrder() async throws {
        let playlist = try await synchronizer.apply(remote, tracks: [songA, songB, songC], from: netease.id)
        let items = try await store.items(in: playlist.id)
        #expect(items.map(\.track.title) == ["晴天", "稻香", "七里香"])
        #expect(playlist.kind == .mirrored)
    }

    @Test func resyncKeepsPinsAndFollowsNewOrder() async throws {
        let playlist = try await synchronizer.apply(remote, tracks: [songA, songB], from: netease.id)
        let first = try await store.items(in: playlist.id)[0]
        let appleVariant = try await store.ingest(
            RemoteTrack(remoteID: "am-1", title: "晴天", artist: "周杰伦", duration: 270),
            from: apple.id
        )
        try await store.pin(appleVariant.id, for: first.entry.id)

        try await synchronizer.apply(remote, tracks: [songC, songB, songA], from: netease.id)
        let items = try await store.items(in: playlist.id)

        #expect(items.map(\.track.title) == ["七里香", "稻香", "晴天"])
        #expect(items[2].entry.id == first.entry.id)
        #expect(items[2].pinnedVariant?.sourceID == apple.id)
    }

    @Test func sameSongFromTwoSourcesBecomesOneTrack() async throws {
        let fromNetease = try await store.ingest(
            RemoteTrack(remoteID: "n1", title: "夜に駆ける", artist: "YOASOBI", duration: 261),
            from: netease.id
        )
        let fromApple = try await store.ingest(
            RemoteTrack(remoteID: "a1", title: "夜に駆ける", artist: "YOASOBI", duration: 262, isrc: "JPP301900491"),
            from: apple.id
        )
        #expect(fromNetease.trackID == fromApple.trackID)
        let track = try await store.track(fromNetease.trackID)
        #expect(track?.isrc == "JPP301900491")
        #expect(try await store.variants(of: fromNetease.trackID).count == 2)
    }

    @Test func removedSongsDisappearOnResync() async throws {
        let playlist = try await synchronizer.apply(remote, tracks: [songA, songB, songC], from: netease.id)
        try await synchronizer.apply(remote, tracks: [songA], from: netease.id)
        #expect(try await store.items(in: playlist.id).count == 1)
    }
}

struct LibraryStoreTests {
    @Test func mixedPlaylistKeepsManualOrder() async throws {
        let database = try AppDatabase.inMemory()
        let store = LibraryStore(database: database)
        let netease = Source(kind: .netease, displayName: "NetEase", priority: 0, configuration: .local)
        let local = Source(kind: .local, displayName: "Local", priority: 1, configuration: .local)
        try await store.save(netease)
        try await store.save(local)

        let one = try await store.ingest(RemoteTrack(remoteID: "1", title: "One", artist: "A"), from: netease.id)
        let two = try await store.ingest(RemoteTrack(remoteID: "two.flac", title: "Two", artist: "B"), from: local.id)
        let three = try await store.ingest(RemoteTrack(remoteID: "3", title: "Three", artist: "C"), from: netease.id)

        let playlist = try await store.createPlaylist(named: "Mix")
        try await store.append([one.trackID, two.trackID, three.trackID], to: playlist.id)

        var items = try await store.items(in: playlist.id)
        try await store.move(items[2].id, to: 0)
        items = try await store.items(in: playlist.id)

        #expect(items.map(\.track.title) == ["Three", "One", "Two"])
        #expect(Set(items.flatMap(\.variants).map(\.sourceID)) == [netease.id, local.id])
    }
}

struct LibraryBrowseTests {
    @Test func groupsAlbumsAndArtistsAndRemembersPreferences() async throws {
        let store = try LibraryStore(database: AppDatabase.inMemory())
        let source = Source(kind: .netease, displayName: "NetEase", priority: 0, configuration: .local)
        try await store.save(source)
        let first = try await store.ingest(RemoteTrack(remoteID: "1", title: "晴天", artist: "周杰伦", album: "叶惠美"), from: source.id)
        _ = try await store.ingest(RemoteTrack(remoteID: "2", title: "东风破", artist: "周杰伦", album: "叶惠美"), from: source.id)

        let albums = try await store.albums()
        #expect(albums.map(\.title) == ["叶惠美"])
        #expect(albums.first?.trackCount == 2)
        #expect(try await store.artists().map(\.name) == ["周杰伦"])

        try await store.setPreferredVariant(first.id, for: first.trackID)
        try await store.setLiked(true, for: first.trackID)
        let track = try #require(try await store.track(first.trackID))
        #expect(track.preferredVariantID == first.id)
        #expect(track.isLiked)

        try await store.recordPlay(of: first.trackID, from: nil)
        #expect(try await store.lastPlay()?.track.track.title == "晴天")
    }
}
