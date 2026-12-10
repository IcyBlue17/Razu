@testable import RazuCore
import Testing

struct VariantResolverTests {
    let netease = Source(kind: .netease, displayName: "NetEase", priority: 0, configuration: .local)
    let apple = Source(kind: .appleMusic, displayName: "Apple Music", priority: 1, configuration: .appleMusic(storefront: nil))
    let local = Source(kind: .local, displayName: "Local", priority: 2, configuration: .local)
    let trackID = Track.ID()

    func variant(_ source: Source, _ tier: AudioQuality.Tier = .high, _ availability: Availability = .playable) -> TrackVariant {
        TrackVariant(
            trackID: trackID,
            sourceID: source.id,
            remoteID: "\(source.kind)",
            quality: AudioQuality(tier: tier),
            availability: availability
        )
    }

    var sources: [Source] {
        [netease, apple, local]
    }

    @Test func followsGlobalPriority() {
        let variants = [variant(local), variant(apple), variant(netease)]
        let ranked = VariantResolver().candidates(for: variants, pinned: nil, in: .init(sources: sources))
        #expect(ranked.map(\.sourceID) == [netease.id, apple.id, local.id])
    }

    @Test func pinnedVariantAlwaysComesFirst() {
        let pinned = variant(local)
        let ranked = VariantResolver().candidates(for: [variant(netease), pinned], pinned: pinned.id, in: .init(sources: sources))
        #expect(ranked.first == pinned)
        #expect(ranked.count == 2)
    }

    @Test func playlistPolicyOverridesGlobalOrder() {
        let policy = SourcePolicy(preferredSources: [apple.id])
        let ranked = VariantResolver().candidates(
            for: [variant(netease), variant(apple)],
            pinned: nil,
            in: .init(sources: sources, policy: policy)
        )
        #expect(ranked.map(\.sourceID) == [apple.id, netease.id])
    }

    @Test func strictPolicyExcludesOtherSources() {
        let policy = SourcePolicy(preferredSources: [apple.id], allowsFallback: false)
        let ranked = VariantResolver().candidates(
            for: [variant(netease), variant(apple)],
            pinned: nil,
            in: .init(sources: sources, policy: policy)
        )
        #expect(ranked.map(\.sourceID) == [apple.id])
    }

    @Test func skipsUnavailableAndDisabled() {
        var disabledApple = apple
        disabledApple.isEnabled = false
        let ranked = VariantResolver().candidates(
            for: [variant(netease, .high, .restricted), variant(apple), variant(local)],
            pinned: nil,
            in: .init(sources: [netease, disabledApple, local])
        )
        #expect(ranked.map(\.sourceID) == [local.id])
    }
}
