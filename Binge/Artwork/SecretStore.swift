//
//  SecretStore.swift
//  Binge
//
//  Where the TMDB key is kept: your login keychain, as a password item named
//  "Binge TMDB key". Tests use MemorySecretStore so they never touch it.
//
//  Binge is signed "to run locally" rather than with a developer certificate,
//  so after each new build macOS asks once whether Binge may read the item.
//  Click Always Allow. Binge only reads the key when it needs TMDB (not at
//  launch), and checking whether a key is saved doesn't read it, so that
//  question never comes up just from opening Settings.
//

import Foundation
import Security

protocol SecretStore: Sendable {
    /// Whether a secret is saved, without reading it (no Keychain prompt).
    func exists() -> Bool
    /// The secret, or nil if none is saved. Throws if it can't be read.
    func read() throws -> String?
    func save(_ secret: String) throws
    func delete() throws
}

/// A Keychain call that failed, with macOS's own explanation.
struct KeychainError: Error, CustomStringConvertible {
    let status: OSStatus
    let action: String

    var description: String {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "no description"
        return "\(action): \(message) (OSStatus \(status))"
    }
}

struct KeychainSecretStore: SecretStore {
    let service: String
    var account = "TMDB"
    var label = "Binge TMDB key"

    /// The real key's item, or, for a test library (`-LibraryStorePath`), a
    /// separate one, so trying things out never touches your real key.
    static var forThisLibrary: KeychainSecretStore {
        KeychainSecretStore(service: LibraryDatabase.usesCustomStore
                            ? "com.jonpike.binge.tmdb.test-library"
                            : "com.jonpike.binge.tmdb")
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func exists() -> Bool {
        var attributes = query
        attributes[kSecReturnAttributes as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(attributes as CFDictionary, nil) == errSecSuccess
    }

    func read() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status, action: "Reading the key")
        }
    }

    func save(_ secret: String) throws {
        let data = Data(secret.utf8)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = label
            item[kSecAttrDescription as String] = "TMDB API key for Binge's artwork"
            let status = SecItemAdd(item as CFDictionary, nil)
            guard status == errSecSuccess else { throw KeychainError(status: status, action: "Saving the key") }
        default:
            throw KeychainError(status: update, action: "Saving the key")
        }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status, action: "Removing the key")
        }
    }
}

/// Keeps the secret in memory: for tests, and for the app while tests run.
final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secret: String?
    /// Make `read()` fail, as a denied Keychain prompt would.
    var failsToRead = false

    init(_ secret: String? = nil) {
        self.secret = secret
    }

    func exists() -> Bool { lock.withLock { secret != nil } }

    func read() throws -> String? {
        try lock.withLock {
            if failsToRead { throw KeychainError(status: errSecAuthFailed, action: "Reading the key") }
            return secret
        }
    }

    func save(_ secret: String) throws { lock.withLock { self.secret = secret } }
    func delete() throws { lock.withLock { secret = nil } }
}
