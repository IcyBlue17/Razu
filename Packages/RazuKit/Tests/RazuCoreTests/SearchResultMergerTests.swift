import Testing
@testable import RazuCore

struct SearchResultMergerTests {
    let netease = Source(kind: .netease, displayName: "网易云", priority: 0, configuration: .local)
    let apple = Source(kind: .appleMusic, displayName: "Apple Music", priority: 1, configuration: .appleMusic(storefront: nil))

    func hit(_ source: Source, _ title: String, _ duration: Double, rank: Int) -> SearchHit {
        let id = "\(source.kind)-\(rank)-\(title)"
        return SearchHit(source: source, track: RemoteTrack(remoteID: id, title: title, artist: "周杰伦", duration: duration), rank: rank)
    }

    @Test func mergesSameSongAcrossSourcesAndPrefersPriority() {
        let results = SearchResultMerger().merge([
            hit(apple, "晴天", 269, rank: 0),
            hit(netease, "晴天", 270, rank: 1),
        ])
        #expect(results.count == 1)
        #expect(results[0].primary.source.id == netease.id)
        #expect(results[0].alternatives.map(\.source.id) == [apple.id])
    }

    @Test func keepsDifferentDurationsApart() {
        let results = SearchResultMerger().merge([hit(apple, "晴天", 269, rank: 0), hit(netease, "晴天", 300, rank: 0)])
        #expect(results.count == 2)
    }

    @Test func neverMergesVersions() {
        let results = SearchResultMerger().merge([
            hit(apple, "晴天 (Live)", 269, rank: 0),
            hit(netease, "晴天 (Live)", 269, rank: 0),
        ])
        #expect(results.count == 2)
    }

    @Test func doesNotMergeTwoHitsFromTheSameSource() {
        let results = SearchResultMerger().merge([hit(netease, "晴天", 269, rank: 0), hit(netease, "晴天", 269, rank: 1)])
        #expect(results.count == 2)
    }
}
