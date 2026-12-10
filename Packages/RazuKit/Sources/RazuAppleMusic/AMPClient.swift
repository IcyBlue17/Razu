import Foundation
import RazuCore
import RazuLyrics
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The private API behind music.apple.com, used only for what MusicKit doesn't offer:
/// word-timed lyrics and motion (editorial video) artwork.
///
/// Needs the web player's developer token and the user's `media-user-token` cookie.
/// Every call can start failing when Apple changes the web player; callers should
/// treat errors as "feature unavailable", not as fatal.
public struct AMPClient: Sendable {
    public struct Tokens: Sendable, Hashable {
        public var developerToken: String
        public var mediaUserToken: String

        public init(developerToken: String, mediaUserToken: String) {
            self.developerToken = developerToken
            self.mediaUserToken = mediaUserToken
        }
    }

    public static let baseURL = URL(string: "https://amp-api.music.apple.com/v1")!

    private let transport: any HTTPTransport
    private let tokens: @Sendable () -> Tokens?

    public init(transport: any HTTPTransport, tokens: @escaping @Sendable () -> Tokens?) {
        self.transport = transport
        self.tokens = tokens
    }

    /// Syllable-timed lyrics, falling back to line-timed lyrics.
    public func lyrics(songID: String, storefront: String) async throws -> Lyrics? {
        for endpoint in ["syllable-lyrics", "lyrics"] {
            do {
                let response = try await get(
                    "catalog/\(storefront)/songs/\(songID)/\(endpoint)",
                    as: Resources<LyricsAttributes>.self
                )
                if let ttml = response.data.first?.attributes.ttml {
                    return try TTMLParser.parse(ttml)
                }
            } catch SourceError.notSignedIn {
                throw SourceError.notSignedIn
            } catch {
                continue
            }
        }
        return nil
    }

    /// An HLS URL of the album's square motion artwork, if it has one.
    public func motionArtwork(albumID: String, storefront: String) async throws -> URL? {
        let response = try await get(
            "catalog/\(storefront)/albums/\(albumID)",
            query: ["extend": "editorialVideo"],
            as: Resources<AlbumAttributes>.self
        )
        let video = response.data.first?.attributes.editorialVideo
        return (video?.motionDetailSquare ?? video?.motionSquareVideo1x1)?.video
    }

    private func get<Value: Decodable>(_ path: String, query: [String: String] = [:], as type: Value.Type) async throws -> Value {
        guard let tokens = tokens() else { throw SourceError.notSignedIn }

        var components = URLComponents(url: Self.baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(tokens.developerToken)", forHTTPHeaderField: "Authorization")
        request.setValue(tokens.mediaUserToken, forHTTPHeaderField: "media-user-token")
        request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")

        do {
            return try await transport.json(Value.self, for: request)
        } catch let SourceError.server(code, _) where code == 401 || code == 403 {
            throw SourceError.notSignedIn
        }
    }
}

// MARK: - Response shapes

struct Resources<Attributes: Decodable>: Decodable {
    struct Resource: Decodable {
        var id: String
        var attributes: Attributes
    }

    var data: [Resource]
}

struct LyricsAttributes: Decodable {
    var ttml: String?
}

struct AlbumAttributes: Decodable {
    struct EditorialVideo: Decodable {
        struct Asset: Decodable {
            var video: URL?
        }

        var motionDetailSquare: Asset?
        var motionSquareVideo1x1: Asset?
    }

    var editorialVideo: EditorialVideo?
}
