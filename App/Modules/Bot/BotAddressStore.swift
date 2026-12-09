import Foundation
import Security

/// Keeps the dashboard address in the Keychain: a hidden page's address works like a password.
protocol BotAddressStoring: Sendable {
    func load() throws -> URL?
    func save(_ url: URL) throws
    func clear() throws
}

struct BotKeychainAddressStore: BotAddressStoring {
    private let service = ShlumPaths.keychainService(for: .bot)
    private let account = "dashboard-address"

    struct KeychainError: Error, CustomStringConvertible {
        let status: OSStatus
        var description: String { "Keychain error \(status)" }
    }

    func load() throws -> URL? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = item as? Data, let text = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: text)
    }

    func save(_ url: URL) throws {
        let data = Data(url.absoluteString.utf8)
        let update = [kSecValueData as String: data] as CFDictionary
        let status = SecItemUpdate(baseQuery as CFDictionary, update)
        if status == errSecItemNotFound {
            var add = baseQuery
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    func clear() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// UI-test storage: lives only for this launch.
final class BotMemoryAddressStore: BotAddressStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var url: URL?

    func load() throws -> URL? {
        lock.withLock { url }
    }

    func save(_ url: URL) throws {
        lock.withLock { self.url = url }
    }

    func clear() throws {
        lock.withLock { url = nil }
    }
}
