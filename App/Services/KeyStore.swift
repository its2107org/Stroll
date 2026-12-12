import Foundation
import Security

/// Keeps Ian's Claude key in the phone's keychain (never in the app's files or backups in plain text).
///
/// If Ian has already put his key into Decant or Agenda, Stroll quietly borrows it, so there's
/// nothing to paste. (All three apps are Ian's own, so they're allowed to share keychain space.)
enum KeyStore {
    private static let service = "stroll.claude"
    private static let account = "api-key"

    /// Where Ian's other apps keep the same key.
    private static var siblings: [(group: String, service: String, app: String)] {
        let info = Bundle.main.infoDictionary ?? [:]
        func group(_ key: String) -> String? {
            guard let value = info[key] as? String, !value.hasPrefix("."), !value.contains("$(") else { return nil }
            return value
        }
        return [
            group("StrollDecantGroup").map { ($0, "decant.claude", "Decant") },
            group("StrollAgendaGroup").map { ($0, "agenda.claude", "Agenda") }
        ].compactMap { $0 }
    }

    nonisolated(unsafe) private static var cached: String?

    static var claudeKey: String? {
        get {
            if let cached { return cached }
            if let own = read(service: service, group: nil) {
                cached = own
                return own
            }
            guard !UserDefaults.standard.bool(forKey: "keyRemoved") else { return nil }
            for sibling in siblings {
                if let borrowed = read(service: sibling.service, group: sibling.group) {
                    write(borrowed)
                    UserDefaults.standard.set(sibling.app, forKey: "keyBorrowedFrom")
                    cached = borrowed
                    return borrowed
                }
            }
            return nil
        }
        set {
            cached = nil
            UserDefaults.standard.removeObject(forKey: "keyBorrowedFrom")
            SecItemDelete(baseQuery(service: service, group: nil) as CFDictionary)
            guard let newValue, !newValue.isEmpty else {
                UserDefaults.standard.set(true, forKey: "keyRemoved")
                return
            }
            UserDefaults.standard.removeObject(forKey: "keyRemoved")
            write(newValue)
            cached = newValue
        }
    }

    static var hasClaudeKey: Bool { Demo.isOn || claudeKey != nil }

    /// "Decant" when the key came from there.
    static var borrowedFrom: String? { UserDefaults.standard.string(forKey: "keyBorrowedFrom") }

    private static func write(_ value: String) {
        var query = baseQuery(service: service, group: nil)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func read(service: String, group: String?) -> String? {
        var query = baseQuery(service: service, group: group)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    private static func baseQuery(service: String, group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}
