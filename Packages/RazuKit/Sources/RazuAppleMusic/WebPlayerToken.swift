import Foundation
import RazuCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads the developer token that music.apple.com ships in its JavaScript bundle,
/// so the user only has to paste their `media-user-token`.
public struct WebPlayerToken: Sendable {
    private let transport: any HTTPTransport
    private static let home = URL(string: "https://music.apple.com/us/browse")!

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func fetch() async throws -> String {
        let page = try await text(at: Self.home)
        guard let scriptPath = Self.firstMatch(of: #"/assets/index[~\-][A-Za-z0-9_\-]+\.js"#, in: page),
              let scriptURL = URL(string: scriptPath, relativeTo: Self.home)
        else { throw SourceError.notFound }

        let script = try await text(at: scriptURL.absoluteURL)
        guard let token = Self.firstMatch(of: #"eyJh[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+"#, in: script)
        else { throw SourceError.notFound }
        return token
    }

    private func text(at url: URL) async throws -> String {
        let (data, _) = try await transport.send(URLRequest(url: url))
        return String(decoding: data, as: UTF8.self)
    }

    static func firstMatch(of pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
    }
}
