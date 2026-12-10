import Foundation
import RazuCore

/// Signs in by scanning a QR code with the NetEase app, the least fragile login the API offers.
public struct NetEaseQRLogin: Sendable {
    public enum State: Equatable, Sendable {
        case waitingForScan
        case waitingForConfirmation
        case expired
        case signedIn(nickname: String?)
    }

    private let client: NetEaseClient
    private let credentials: any CredentialStore
    private let credentialKey: String

    public init(source: Source, serverURL: URL, credentials: any CredentialStore, transport: any HTTPTransport) {
        self.credentials = credentials
        credentialKey = source.credentialKey ?? CredentialKey.neteaseCookie(source.id)
        client = NetEaseClient(serverURL: serverURL, transport: transport, cookie: { nil })
    }

    /// Returns the login key and the text to render as a QR code.
    public func start() async throws -> (key: String, qrContent: String) {
        let key = try await client.get("login/qr/key", as: NetEaseDTO.QRKey.self).data.unikey
        let qr = try await client.get("login/qr/create", ["key": key], as: NetEaseDTO.QRCreate.self)
        return (key, qr.data.qrurl)
    }

    /// Polls once. Stores the cookie when the user confirms on their phone.
    public func check(key: String) async throws -> State {
        let response = try await client.get("login/qr/check", ["key": key], as: NetEaseDTO.QRCheck.self)
        switch response.code {
        case 800:
            return .expired
        case 802:
            return .waitingForConfirmation
        case 803:
            guard let cookie = response.cookie, !cookie.isEmpty else {
                throw SourceError.server(code: 803, message: "登录成功但服务器没有返回 cookie")
            }
            try credentials.setSecret(cookie, for: credentialKey)
            return .signedIn(nickname: response.nickname)
        default:
            return .waitingForScan
        }
    }
}
