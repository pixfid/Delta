import Foundation
import OSLog
import Security

protocol CredentialStore: Sendable {
    func load() -> Session?
    func save(_ session: Session) throws
    func delete()
}

struct KeychainStore: CredentialStore {
    struct Failure: Error { let status: OSStatus }

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.projectdelta.player.session", kSecAttrAccount: "server"]
    }

    func load() -> Session? {
        var request = query
        request[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    func save(_ session: Session) throws {
        delete()
        var item = query
        item[kSecValueData] = try JSONEncoder().encode(session)
        // Background playback goes on behind a locked screen; the item stays
        // out of backups and other devices.
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            Logger.storage.error("keychain write failed: \(status)")
            throw Failure(status: status)
        }
    }

    func delete() { SecItemDelete(query as CFDictionary) }
}
