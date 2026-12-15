import Foundation
import Security

enum KeychainError: LocalizedError, Sendable {
    case status(OSStatus), encoding
    var errorDescription: String? { switch self { case .status(let s): "钥匙串错误(\(s))"; case .encoding: "编码失败" } }
}

/// 最小 Keychain 封装（凭据绝不明文落盘）
enum KeychainStore: Sendable {
    private static let svc = "com.cook.qingke.secure"
    private static func base(_ acc: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: svc, kSecAttrAccount as String: acc] }

    static func save(_ value: String, account: String) throws {
        guard let d = value.data(using: .utf8) else { throw KeychainError.encoding }
        let q = base(account), attrs: [String: Any] = [kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let st = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if st == errSecSuccess { return }
        if st == errSecItemNotFound {
            var add = q; attrs.forEach { add[$0.key] = $0.value }
            let a = SecItemAdd(add as CFDictionary, nil); guard a == errSecSuccess else { throw KeychainError.status(a) }; return
        }
        throw KeychainError.status(st)
    }

    static func read(account: String) throws -> String? {
        var q = base(account); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var res: AnyObject?; let st = SecItemCopyMatching(q as CFDictionary, &res)
        if st == errSecItemNotFound { return nil }
        guard st == errSecSuccess, let d = res as? Data else { throw KeychainError.status(st) }
        return String(data: d, encoding: .utf8)
    }

    static func delete(account: String) throws {
        let st = SecItemDelete(base(account) as CFDictionary)
        guard st == errSecSuccess || st == errSecItemNotFound else { throw KeychainError.status(st) }
    }
}
