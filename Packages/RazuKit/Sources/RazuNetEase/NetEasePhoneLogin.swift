import Foundation
import RazuCore

/// Signs in with a phone number and an SMS code, the fallback when scanning isn't handy.
public struct NetEasePhoneLogin: Sendable {
    private struct LoginResponse: Decodable {
        struct Profile: Decodable {
            var nickname: String?
        }

        var cookie: String?
        var profile: Profile?
    }

    private struct Empty: Decodable {}

    private let client: NetEaseClient
    private let credentials: any CredentialStore
    private let credentialKey: String

    public init(source: Source, serverURL: URL, credentials: any CredentialStore, transport: any HTTPTransport) {
        self.credentials = credentials
        credentialKey = source.credentialKey ?? CredentialKey.neteaseCookie(source.id)
        client = NetEaseClient(serverURL: serverURL, transport: transport, cookie: { nil })
    }

    /// Asks NetEase to text a verification code to `phone` (mainland numbers by default).
    public func sendCode(to phone: String, countryCode: String = "86") async throws {
        _ = try await client.get("captcha/sent", ["phone": phone, "ctcode": countryCode], as: Empty.self)
    }

    /// Logs in with the texted code and stores the session cookie. Returns the nickname.
    @discardableResult
    public func login(phone: String, code: String, countryCode: String = "86") async throws -> String? {
        let response = try await client.get(
            "login/cellphone",
            ["phone": phone, "captcha": code, "countrycode": countryCode],
            as: LoginResponse.self
        )
        guard let cookie = response.cookie, !cookie.isEmpty else {
            throw SourceError.server(code: 200, message: "登录成功但服务器没有返回 cookie")
        }
        try credentials.setSecret(cookie, for: credentialKey)
        return response.profile?.nickname
    }
}
