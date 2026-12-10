import Foundation
import RazuCore
@testable import RazuNetEase
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers requests from fixture files keyed by path, and records what was asked.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    var responses: [String: Data] = [:]
    private(set) var requests: [URLRequest] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let path = request.url!.path
        guard let data = responses[path] else { throw URLError(.fileDoesNotExist) }
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

struct NetEaseSourceTests {
    let transport = StubTransport()
    let credentials = InMemoryCredentialStore()
    let netease: NetEaseSource

    init() throws {
        let source = Source(
            kind: .netease,
            displayName: "NetEase",
            priority: 0,
            configuration: .netease(serverURL: URL(string: "https://nas.local:3000")!)
        )
        try credentials.setSecret("MUSIC_U=abc", for: CredentialKey.neteaseCookie(source.id))
        netease = NetEaseSource(
            source: source,
            serverURL: URL(string: "https://nas.local:3000")!,
            credentials: credentials,
            transport: transport
        )
    }

    @Test func mapsPlaylistTracksAndPrivileges() async throws {
        transport.responses["/playlist/detail"] = try fixture("playlist-detail")
        transport.responses["/playlist/track/all"] = try fixture("playlist-tracks")
        let tracks = try await netease.tracks(inPlaylist: "42")

        #expect(tracks.map(\.title) == ["晴天", "Gone"])
        #expect(tracks[0].duration == 269)
        #expect(tracks[0].quality?.tier == .lossless)
        #expect(tracks[0].availability == .playable)
        #expect(tracks[1].artist == "A / B")
        #expect(tracks[1].availability == .unavailable)
    }

    @Test func sendsTheStoredCookie() async throws {
        transport.responses["/playlist/detail"] = try fixture("playlist-detail")
        transport.responses["/playlist/track/all"] = try fixture("playlist-tracks")
        _ = try await netease.tracks(inPlaylist: "42")
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Cookie") == "MUSIC_U=abc")
    }

    @Test func prefersWordTimedLyricsWithTranslation() async throws {
        transport.responses["/lyric/new"] = try fixture("lyric")
        let lyrics = try #require(try await netease.lyrics(for: "186016"))
        #expect(lyrics.timing == .word)
        #expect(lyrics.lines[0].text == "故事")
        #expect(lyrics.lines[0].translation == "The little yellow flower")
    }

    @Test func serverErrorCodesBecomeSourceErrors() async throws {
        transport.responses["/song/url/v1"] = Data(#"{"code":301,"msg":"需要登录"}"#.utf8)
        await #expect(throws: SourceError.notSignedIn) {
            _ = try await netease.playableAsset(for: "1", quality: .best)
        }
    }
}
