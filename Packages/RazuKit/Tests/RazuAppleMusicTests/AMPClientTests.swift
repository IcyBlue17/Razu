import Foundation
@testable import RazuAppleMusic
import RazuCore
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    var body = Data()
    var status = 200
    private(set) var lastRequest: URLRequest?

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastRequest = request
        return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

struct AMPClientTests {
    let transport = RecordingTransport()
    var client: AMPClient {
        AMPClient(transport: transport) { .init(developerToken: "dev", mediaUserToken: "mut") }
    }

    @Test func requestsSyllableLyricsWithBothTokens() async throws {
        let ttml = #"<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Line"><body><div><p begin="1.0" end="2.0">Hi</p></div></body></tt>"#
        let json = try JSONSerialization.data(withJSONObject: ["data": [["id": "1", "attributes": ["ttml": ttml]] as [String: Any]]])
        transport.body = json

        let lyrics = try #require(try await client.lyrics(songID: "123", storefront: "jp"))

        #expect(lyrics.lines.map(\.text) == ["Hi"])
        let request = try #require(transport.lastRequest)
        #expect(request.url?.path == "/v1/catalog/jp/songs/123/syllable-lyrics")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer dev")
        #expect(request.value(forHTTPHeaderField: "media-user-token") == "mut")
    }

    @Test func expiredTokensReadAsSignedOut() async throws {
        transport.status = 401
        await #expect(throws: SourceError.notSignedIn) {
            _ = try await client.motionArtwork(albumID: "1", storefront: "us")
        }
    }

    @Test func findsDeveloperTokenInBundle() {
        let script = #"var a="x",t="eyJhbGciOiJFUzI1NiJ9.eyJpc3MiOiJ4In0.c2lnbmF0dXJl";"#
        #expect(WebPlayerToken.firstMatch(of: #"eyJh[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+"#, in: script)
            == "eyJhbGciOiJFUzI1NiJ9.eyJpc3MiOiJ4In0.c2lnbmF0dXJl")
    }
}
