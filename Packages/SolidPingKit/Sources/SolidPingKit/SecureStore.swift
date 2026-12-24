import Foundation
import Security

/// Small keychain store shared by the app, its widgets and its notification
/// extension, or by the watch app and its complications.
public struct SecureStore: Sendable {
    public static let appGroup = "group.io.solidping.app"
    #if os(watchOS)
        /// The watch has its own keychain: nothing here is shared with the iPhone.
        public static let shared = SecureStore(accessGroup: "W6ZV98U42L.io.solidping.app.watchkitapp")
    #else
        /// The app group doubles as the keychain access group.
        public static let shared = SecureStore(accessGroup: appGroup)
    #endif

    private let accessGroup: String?
    private let service = "io.solidping.app"

    public init(accessGroup: String?) {
        self.accessGroup = accessGroup
    }

    public enum Key: String, Sendable {
        case session
        case pushKeys
    }

    private func query(_ key: Key) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    public func load<T: Decodable>(_ key: Key, as type: T.Type = T.self) -> T? {
        var query = query(key)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    public func save(_ value: some Encodable, for key: Key) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        // Alerts and widgets run while the phone is locked, hence "after first
        // unlock"; "this device only" keeps the values out of backups.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = query(key).merging(attributes) { _, new in new }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    public func delete(_ key: Key) {
        SecItemDelete(query(key) as CFDictionary)
    }
}
