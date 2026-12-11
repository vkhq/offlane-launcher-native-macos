#if canImport(AppKit)
import Darwin
import Foundation
import Security

/// Checks the process at the other end of the core's socket against a code
/// requirement ("Offlane's own binary") before the launcher says anything to
/// it, so a process squatting on the socket's path is never sent `hello`.
enum PeerCheck {
    enum Verdict: Equatable {
        /// Its running code is valid and meets the requirement.
        case trusted
        /// It doesn't, or its code couldn't be found or read: the status says
        /// which (errSecCSReqFailed for a valid signature of someone else).
        case refused(OSStatus)
    }

    /// Whether the process with `token` meets `requirement` (code
    /// requirement language, as `codesign -r` takes it).
    static func check(_ token: audit_token_t, requirement text: String) -> Verdict {
        var requirement: SecRequirement?
        var status = SecRequirementCreateWithString(text as CFString, [], &requirement)
        guard status == errSecSuccess, let requirement else { return .refused(status) }
        guard let code = guest(token, status: &status) else { return .refused(status) }
        status = SecCodeCheckValidity(code, [], requirement)
        return status == errSecSuccess ? .trusted : .refused(status)
    }

    /// What signed the process with `token`, for logs: its identifier and
    /// team, or "ad hoc".
    static func describe(_ token: audit_token_t) -> String {
        var status: OSStatus = errSecSuccess
        var staticCode: SecStaticCode?
        guard let code = guest(token, status: &status),
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode
        else { return "unknown (\(status))" }
        var info: CFDictionary?
        SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let dict = (info as? [CFString: Any]) ?? [:]
        let identifier = dict[kSecCodeInfoIdentifier] as? String ?? "no identifier"
        let team = dict[kSecCodeInfoTeamIdentifier] as? String ?? "no team (ad hoc or Apple)"
        return "\(identifier), \(team)"
    }

    /// Whether an app on disk (its bundle, as sealed by its signature)
    /// meets `requirement`: checked before starting a program from it.
    static func checkBundle(_ url: URL, requirement text: String) -> Verdict {
        var requirement: SecRequirement?
        var status = SecRequirementCreateWithString(text as CFString, [], &requirement)
        guard status == errSecSuccess, let requirement else { return .refused(status) }
        var code: SecStaticCode?
        status = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        guard status == errSecSuccess, let code else { return .refused(status) }
        status = SecStaticCodeCheckValidity(code, [], requirement)
        return status == errSecSuccess ? .trusted : .refused(status)
    }

    /// Whether an app on disk is whole as its signature seals it, and meets
    /// `requirement` when there is one: what a bundle part way through
    /// being replaced isn't.
    static func sealIsValid(_ url: URL, requirement text: String?) -> Bool {
        if let text { return checkBundle(url, requirement: text) == .trusted }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, [], nil) == errSecSuccess
    }

    /// Whether this launcher is signed by a team (as Offlane's packaging
    /// signs it), not ad hoc as a development build is.
    static func selfIsTeamSigned() -> Bool {
        var code: SecCode?
        var staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode
        else { return false }
        var info: CFDictionary?
        SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        return ((info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String)?.isEmpty == false
    }

    /// This process's own designated requirement: what it alone meets
    /// (for tests that serve a socket from the test process itself).
    static func ownRequirement() -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess
        else { return nil }
        return text as String?
    }

    private static func guest(_ token: audit_token_t, status: inout OSStatus) -> SecCode? {
        var token = token
        let data = Data(bytes: &token, count: MemoryLayout<audit_token_t>.size)
        let attributes = [kSecGuestAttributeAudit: data] as CFDictionary
        var code: SecCode?
        status = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
        return status == errSecSuccess ? code : nil
    }
}
#endif
