#if canImport(AppKit)
import Foundation
import LauncherKit
import Security
import XCTest

@testable import LauncherApp

/// The packaged launcher's secret read from a real keychain: a throwaway
/// file-based keychain made for each test, holding the item by the core's
/// service and account. Trusted by this process: read, and the core's
/// challenge answered over a socket. Trusted by nothing: refused at once,
/// with no dialog. Missing, or the wrong size: said so.
final class LauncherKeychainTests: XCTestCase {
    /// Each step said on stderr at once, so a step that hangs is named.
    private func note(_ step: String) {
        FileHandle.standardError.write(Data("keychain test: \(name): \(step)\n".utf8))
    }

    private var folder: URL!
    private var path: String!
    private var keychain: SecKeychain!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ofl-keychain-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        path = folder.appendingPathComponent("throwaway.keychain-db").path
        let password = "throwaway"
        var made: SecKeychain?
        note("making the keychain")
        let status = SecKeychainCreate(path, UInt32(password.utf8.count), password, false, nil, &made)
        XCTAssertEqual(status, errSecSuccess, "the throwaway keychain couldn't be made")
        keychain = try XCTUnwrap(made)
        note("keychain made (\(status))")
    }

    override func tearDownWithError() throws {
        note("deleting the keychain")
        if let keychain { note("deleted (\(SecKeychainDelete(keychain)))") }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Adds the launcher's item, trusting this process (`trusted == nil`,
    /// the creator) or the programs given (none: nobody may read it unasked).
    private func addItem(_ secret: [UInt8], trusted: [SecTrustedApplication]? = nil) throws {
        note("adding the item (\(secret.count) bytes, trusted \(trusted.map { "\($0.count) apps" } ?? "this process"))")
        var access: SecAccess?
        XCTAssertEqual(SecAccessCreate("Offlane Launcher" as CFString, trusted as CFArray?, &access), errSecSuccess)
        let status = SecItemAdd([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Contract.Connection.LauncherSecret.service,
            kSecAttrAccount as String: Contract.Connection.LauncherSecret.account,
            kSecValueData as String: Data(secret),
            kSecUseKeychain as String: keychain as Any,
            kSecAttrAccess as String: access as Any,
            kSecUseDataProtectionKeychain as String: false,
        ] as CFDictionary, nil)
        XCTAssertEqual(status, errSecSuccess, "the item couldn't be added")
        note("item added (\(status))")
    }

    private var reader: KeychainLauncherSecret { KeychainLauncherSecret(keychainPath: path) }

    /// Reads on another thread, failing the test if the read doesn't come
    /// back (a dialog waiting for someone to answer it).
    private func readWithin(_ seconds: Double) -> Result<[UInt8], LauncherSecretError>? {
        let reader = reader
        let done = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var result: Result<[UInt8], LauncherSecretError>? }
        let box = Box()
        note("reading")
        DispatchQueue.global().async {
            do throws(LauncherSecretError) {
                box.result = .success(try reader.read())
            } catch {
                box.result = .failure(error)
            }
            done.signal()
        }
        guard done.wait(timeout: .now() + seconds) == .success else {
            XCTFail("the keychain read didn't come back: a dialog may have been asked for")
            return nil
        }
        note("read: \(String(describing: box.result))")
        return box.result
    }

    func testReadsTheItemItIsTrustedBy() throws {
        let secret = (0..<32).map { UInt8($0 * 7 & 0xFF) }
        try addItem(secret)
        XCTAssertEqual(readWithin(15), .success(secret))
    }

    func testAnItemThatWouldNeedADialogIsRefusedAtOnce() throws {
        try addItem([UInt8](repeating: 9, count: 32), trusted: [])
        let started = Date()
        let result = readWithin(15)
        XCTAssertEqual(result, .failure(.notAllowed))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    }

    func testAMissingItemIsSaid() {
        XCTAssertEqual(readWithin(15), .failure(.missing))
    }

    func testAnItemOfTheWrongSizeIsSaid() throws {
        try addItem([UInt8](repeating: 1, count: 16))
        XCTAssertEqual(readWithin(15), .failure(.wrongSize(16)))
    }

    /// A locked keychain can't be read without asking for its password.
    func testALockedKeychainIsRefusedAtOnce() throws {
        try addItem([UInt8](repeating: 3, count: 32))
        note("locking")
        XCTAssertEqual(SecKeychainLock(keychain), errSecSuccess)
        XCTAssertEqual(readWithin(15), .failure(.notAllowed))
    }

    /// The whole way: over a socket, a core holding the same secret sends
    /// its challenge, the launcher reads the item and answers, and is let in.
    @MainActor
    func testAnswersTheCoresChallengeWithTheItem() async throws {
        let secret = (0..<32).map { UInt8(255 - $0) }
        try addItem(secret)
        let socket = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: FakeScenario(name: "t", searches: ["saf": CoreSocketTests.saf], launcherSecret: secret))
        let server = try FakeCoreServer(path: socket, core: core)
        defer { server.stop() }
        let (_, hello) = CoreTrust.forThisLauncher(environment: [:], launcherSecret: reader)
        let connection = CoreConnector.connection(
            trust: try CoreSocketTests.ownTrust(), hello: hello, path: { socket }, options: CoreSocketTests.quick)
        await connection.start()
        let found = try await connection.search("saf", seq: 1)
        XCTAssertEqual(found.sections, CoreSocketTests.saf.sections)
        let sent = await core.received.first
        guard case .request(let request) = sent else { return XCTFail("no hello") }
        XCTAssertEqual(request.method, "hello")
        XCTAssertEqual(request.params?.objectValue?["build"], "packaged")
        XCTAssertNil(request.params?.objectValue?["dev"])
        XCTAssertEqual(request.params?.objectValue?["proof"]?.stringValue?.count, 64)
        await connection.stop()
    }

    /// With the item trusting nobody, the core is never greeted and the
    /// panel's notice says it can't connect.
    @MainActor
    func testAnUntrustedItemShowsCantConnect() async throws {
        try addItem([UInt8](repeating: 4, count: 32), trusted: [])
        let socket = FakeCoreServer.temporaryPath()
        let core = FakeCore(scenario: FakeScenario(name: "t", launcherSecret: [UInt8](repeating: 4, count: 32)))
        let server = try FakeCoreServer(path: socket, core: core)
        defer { server.stop() }
        let (_, hello) = CoreTrust.forThisLauncher(environment: [:], launcherSecret: reader)
        let connection = CoreConnector.connection(
            trust: try CoreSocketTests.ownTrust(), hello: hello, path: { socket }, options: CoreSocketTests.quick)
        await connection.start()
        let deadline = Date().addingTimeInterval(10)
        while await connection.status != .refused(LauncherSecretError.notAllowed.reason), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let status = await connection.status
        XCTAssertEqual(status, .refused(LauncherSecretError.notAllowed.reason))
        XCTAssertEqual(AwayNotice.forStatus(status)?.kind, .refused)
        let received = await core.received
        XCTAssertTrue(received.isEmpty)
        await connection.stop()
    }
}
#endif
