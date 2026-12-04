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
/// set to fail (as the core's contract asks) and with the keychain's user
/// interaction off while it runs, so a copy of the launcher the item
/// doesn't trust is an error here and the panel says it can't connect. A
/// locked keychain isn't read at all (a read there waits for it to be
/// unlocked, prompts or not): it says the same. Only the person's default
/// (login) file-based keychain is searched, never the data protection one. The launcher only reads the item: it never makes,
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
        let keychain = try Self.keychain(at: keychainPath)
        // A locked keychain isn't read at all: even with prompts off, a read
        // waits there for it to be unlocked.
        var state: SecKeychainStatus = 0
        let looked = SecKeychainGetStatus(keychain, &state)
        guard looked == errSecSuccess else { throw looked == errSecNoSuchKeychain ? .missing : .unreadable(looked) }
        guard state & SecKeychainStatus(kSecUnlockStateStatus) != 0 else { throw .notAllowed }
        query[kSecMatchSearchList as String] = [keychain]
        var found: CFTypeRef?
        let status = Self.withoutAsking { SecItemCopyMatching(query as CFDictionary, &found) }
        return try Self.secret(status: status, found: found)
    }

    /// The keychain searched: the file at `path` (tests), or the person's
    /// login keychain, where the core keeps the item.
    static func keychain(at path: String?) throws(LauncherSecretError) -> SecKeychain {
        var keychain: SecKeychain?
        let status = path.map { SecKeychainOpen($0, &keychain) }
            ?? SecKeychainCopyDomainDefault(.user, &keychain)
        guard status == errSecSuccess, let keychain else {
            throw status == errSecNoSuchKeychain || status == errSecNoDefaultKeychain ? .missing : .unreadable(status)
        }
        return keychain
    }

    /// Runs `body` with the file-based keychain's user interaction off, so
    /// an access list that would ask, or a locked keychain, fails with
    /// `errSecInteractionNotAllowed` instead of showing a dialog: the
    /// authentication-UI key alone doesn't stop those for a file-based
    /// keychain. The switch is the process's; the launcher reads no other
    /// keychain item, and it is put back after.
    private static let interaction = NSLock()
    static func withoutAsking(_ body: () -> OSStatus) -> OSStatus {
        interaction.lock()
        defer { interaction.unlock() }
        var was: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&was)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(was.boolValue) }
        return body()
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
