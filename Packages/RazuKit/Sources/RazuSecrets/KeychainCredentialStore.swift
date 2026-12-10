#if canImport(KeychainAccess)
import KeychainAccess
import RazuCore

/// Stores connector secrets in the Keychain, available after first unlock so
/// background playback can refresh streams while the phone is locked.
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    /// `Keychain` is an immutable wrapper around thread-safe Security calls.
    private let keychain: Keychain

    public init(service: String = "app.razu.credentials") {
        keychain = Keychain(service: service).accessibility(.afterFirstUnlock)
    }

    public func secret(for key: String) throws -> String? {
        try keychain.get(key)
    }

    public func setSecret(_ secret: String?, for key: String) throws {
        if let secret {
            try keychain.set(secret, key: key)
        } else {
            try keychain.remove(key)
        }
    }
}
#endif
