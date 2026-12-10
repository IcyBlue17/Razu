import Foundation
import RazuCore
@testable import RazuNetEase
import Testing

struct NetEasePhoneLoginTests {
    let source = Source(kind: .netease, displayName: "网易云", priority: 0, configuration: .netease(serverURL: URL(string: "https://nas.local:3000")!))

    @Test func storesTheCookieAndReturnsTheNickname() async throws {
        let transport = StubTransport()
        let credentials = InMemoryCredentialStore()
        transport.responses["/login/cellphone"] = Data(#"{"code":200,"cookie":"MUSIC_U=abc","profile":{"nickname":"icy"}}"#.utf8)
        let login = NetEasePhoneLogin(source: source, serverURL: URL(string: "https://nas.local:3000")!, credentials: credentials, transport: transport)

        let nickname = try await login.login(phone: "13800000000", code: "1234")

        #expect(nickname == "icy")
        #expect(try credentials.secret(for: CredentialKey.neteaseCookie(source.id)) == "MUSIC_U=abc")
        let query = try #require(transport.requests.last?.url?.query)
        #expect(query.contains("captcha=1234"))
    }

    @Test func rejectsAWrongCode() async {
        let transport = StubTransport()
        transport.responses["/login/cellphone"] = Data(#"{"code":503,"message":"验证码错误"}"#.utf8)
        let login = NetEasePhoneLogin(source: source, serverURL: URL(string: "https://nas.local:3000")!, credentials: InMemoryCredentialStore(), transport: transport)
        await #expect(throws: SourceError.self) { try await login.login(phone: "13800000000", code: "0000") }
    }
}
