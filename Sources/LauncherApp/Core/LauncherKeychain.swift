#if canImport(AppKit)
import Foundation
import LauncherKit
import Security

/// A packaged launcher's own secret, read from the item a packaged core
/// makes in the person's login keychain (`Contract.Connection.LauncherSecret`:
/// a generic password, by service and account). The item's access list
/// names the core and the launcher inside Offlane.app by their code
/// signatures, so that launcher reads it without anyone being asked.
///
/// The read never shows a dialog: it is made with `kSecUseAuthenticationUI`
/// set to fail (as the core's contract asks), so a copy of the launcher the
/// item doesn't trust, or a locked keychain, is an error here and the panel
/// says it can't connect. The file-based keychain is searched, never the
/// data protection one. The launcher only reads the item: it never makes,
/// changes or removes it, and keeps the secret no longer than one answer.
struct KeychainLauncherSecret: LauncherSecretSource {
    var service = Contract.Connection.LauncherSecret.service
    var account = Contract.Connection.LauncherSecret.account
    /// A keychain file to search in place of the person's search list: for
    /// tests, with a throwaway keychain.
    var keychainPath: String?

    func read() throws(LauncherSecretError) -> [UInt8] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseDataProtectionKeychain as String: false,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        if let keychainPath {
            var keychain: SecKeychain?
            let opened = SecKeychainOpen(keychainPath, &keychain)
            guard opened == errSecSuccess, let keychain else { throw .unreadable(opened) }
            query[kSecMatchSearchList as String] = [keychain]
        }
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        return try Self.secret(status: status, found: found)
    }

    /// What a read's status and result mean for the launcher.
    static func secret(status: OSStatus, found: CFTypeRef?) throws(LauncherSecretError) -> [UInt8] {
        switch status {
        case errSecSuccess:
            guard let data = found as? Data else { throw .unreadable(status) }
            guard data.count == LauncherProof.secretBytes else { throw .wrongSize(data.count) }
            return [UInt8](data)
        case errSecItemNotFound, errSecNoSuchKeychain:
            throw .missing
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled, errSecInteractionRequired:
            throw .notAllowed
        default:
            throw .unreadable(status)
        }
    }
}
#endif
