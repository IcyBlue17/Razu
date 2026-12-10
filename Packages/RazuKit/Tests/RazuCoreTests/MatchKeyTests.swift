import Testing
@testable import RazuCore

struct MatchKeyTests {
    @Test func ignoresCaseWidthAndPunctuation() {
        #expect(MatchKey(title: "Ｌｅｍｏｎ", artist: "米津玄師") == MatchKey(title: "lemon!", artist: "米津玄師"))
    }

    @Test func dropsFeaturingCreditsAndSecondaryArtists() {
        let netease = MatchKey(title: "Stay (feat. Justin Bieber)", artist: "The Kid LAROI / Justin Bieber")
        let apple = MatchKey(title: "STAY", artist: "The Kid LAROI & Justin Bieber")
        #expect(netease == apple)
    }

    @Test func keepsVersionMarkers() {
        #expect(MatchKey(title: "晴天 (Live)", artist: "周杰伦") != MatchKey(title: "晴天", artist: "周杰伦"))
    }
}

struct TrackMatcherTests {
    let matcher = TrackMatcher()
    let track = Track(title: "夜に駆ける", artist: "YOASOBI", duration: 261, isrc: "JPP301900491")

    @Test func isrcIsDecisive() {
        let remote = RemoteTrack(remoteID: "1", title: "Racing Into The Night", artist: "YOASOBI", isrc: "jpp301900491")
        #expect(matcher.confidence(remote, against: track) == 1)
    }

    @Test func nameMatchNeedsCloseDuration() {
        let close = RemoteTrack(remoteID: "1", title: "夜に駆ける", artist: "YOASOBI", duration: 262)
        let far = RemoteTrack(remoteID: "2", title: "夜に駆ける", artist: "YOASOBI", duration: 300)
        #expect(matcher.confidence(close, against: track) > 0.75)
        #expect(matcher.confidence(far, against: track) == 0)
    }
}
