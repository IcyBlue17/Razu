import Synchronization

/// Where connectors read and write secrets (cookies, tokens).
///
/// The app uses the Keychain implementation from `RazuSecrets`; tests use `InMemoryCredentialStore`.
public protocol CredentialStore: Sendable {
    func secret(for key: String) throws -> String?
    func setSecret(_ secret: String?, for key: String) throws
}

/// Keys used by the built-in connectors, namespaced by source id.
public enum CredentialKey {
    public static func neteaseCookie(_ source: Source.ID) -> String {
        "netease.cookie.\(source)"
    }

    public static func appleMusicMediaUserToken(_ source: Source.ID) -> String {
        "applemusic.mut.\(source)"
    }

    public static func appleMusicDeveloperToken(_ source: Source.ID) -> String {
        "applemusic.devtoken.\(source)"
    }
}

public final class InMemoryCredentialStore: CredentialStore {
    private let storage: Mutex<[String: String]>

    public init(_ initial: [String: String] = [:]) {
        storage = Mutex(initial)
    }

    public func secret(for key: String) throws -> String? {
        storage.withLock { $0[key] }
    }

    public func setSecret(_ secret: String?, for key: String) throws {
        storage.withLock { $0[key] = secret }
    }
}
