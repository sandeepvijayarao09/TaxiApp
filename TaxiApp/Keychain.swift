//
//  Keychain.swift
//  TaxiApp
//
//  Where the session token lives.
//
//  Not `UserDefaults`. A token in UserDefaults is a plist in the app
//  container: readable from a file-system backup, from a jailbroken device,
//  and by anything that can reach the container. The Keychain is encrypted,
//  and `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` says two further
//  things about this particular secret — it never leaves this device in a
//  backup, and it is unavailable until the user has unlocked the phone once
//  since boot.
//
//  `ThisDeviceOnly` is the deliberate half. It means restoring a backup onto a
//  new phone does not restore the session, which is correct: a credential that
//  survives a device migration is a credential that outlived the trust that
//  created it.
//

import Foundation
import Security

/// A single named secret in the Keychain.
struct KeychainItem {
    let service: String
    let account: String

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Writes the value, replacing anything already stored under this name.
    ///
    /// Delete-then-add rather than `SecItemUpdate`: it is one code path
    /// instead of two, and the two differ precisely when the item's presence
    /// is uncertain, which is when a bug would hide.
    func save(_ value: String) throws {
        SecItemDelete(baseQuery as CFDictionary)

        var query = baseQuery
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Removes the value. Not finding one is success: the caller wanted it
    /// gone, and it is gone.
    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus

    var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown"
        return "Keychain error \(status): \(message)"
    }
}

extension KeychainItem {
    /// The rider's session token.
    static let sessionToken = KeychainItem(
        service: "com.sandeepvijayarao.TaxiApp",
        account: "session-token"
    )
}
