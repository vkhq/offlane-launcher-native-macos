import Foundation
import Testing

@testable import LauncherKit

/// A keychain stand-in: hands out a secret, or fails as the real one can,
/// and counts its reads.
final class FakeLauncherSecret: LauncherSecretSource, @unchecked Sendable {
    private let lock = NSLock()
    private var answer: Result<[UInt8], LauncherSecretError>
    private var count = 0

    init(_ answer: Result<[UInt8], LauncherSecretError>) { self.answer = answer }

    func read() throws(LauncherSecretError) -> [UInt8] {
        lock.lock()
        count += 1
        let now = answer
        lock.unlock()
        return try now.get()
    }

    func set(_ new: Result<[UInt8], LauncherSecretError>) {
        lock.lock()
        answer = new
        lock.unlock()
    }

    var reads: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private func bytes(_ hex: String) -> [UInt8] { Hex.decode(hex)! }

struct LauncherProofTests {
    static let golden: JSONObject = try! JSONText.parse(Array(Fixtures.data("golden/proof.json"))).objectValue!

    @Test func sha256AsFIPS180Has() {
        #expect(Hex.encode(SHA256.hash([])) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(Hex.encode(SHA256.hash(Array("abc".utf8))) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(Hex.encode(SHA256.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)))
            == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        #expect(Hex.encode(SHA256.hash([UInt8](repeating: 0x61, count: 1_000_000)))
            == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    /// RFC 4231's test cases 1, 2, 6 and 7 (keys shorter than, and longer
    /// than, a block).
    @Test func hmacAsRFC4231Has() {
        #expect(Hex.encode(HMACSHA256.mac(key: [UInt8](repeating: 0x0b, count: 20), message: Array("Hi There".utf8)))
            == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
        #expect(Hex.encode(HMACSHA256.mac(key: Array("Jefe".utf8), message: Array("what do ya want for nothing?".utf8)))
            == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
        let long = [UInt8](repeating: 0xaa, count: 131)
        #expect(Hex.encode(HMACSHA256.mac(key: long, message: Array("Test Using Larger Than Block-Size Key - Hash Key First".utf8)))
            == "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54")
        let message = "This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm."
        #expect(Hex.encode(HMACSHA256.mac(key: long, message: Array(message.utf8)))
            == "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2")
    }

    /// The proof is what the core's own `proofFor` makes, in lowercase (the
    /// core takes no other case).
    @Test func proofsAsTheCoreMakesThem() throws {
        #expect(Self.golden["secretBytes"] == 32)
        #expect(Self.golden["devSecretVariable"]?.stringValue == Contract.Connection.developmentSecretVariable)
        let cases = try #require(Self.golden["cases"]?.arrayValue)
        #expect(cases.count == 5)
        for item in cases {
            let item = try #require(item.objectValue)
            let challenge = Contract.Challenge(nonce: item["nonce"]!.stringValue!, connection: item["connection"]!.stringValue!)
            let proof = try LauncherProof.proof(secret: bytes(item["secret"]!.stringValue!), challenge: challenge)
            #expect(proof == item["proof"]?.stringValue)
            #expect(item["matches"] == true && item["matchesUpperCase"] == false && item["otherSecretMatches"] == false)
        }
    }

    @Test func aSecretOrNonceOfTheWrongSizeMakesNoProof() {
        let challenge = Contract.Challenge(nonce: String(repeating: "0", count: 64), connection: "c")
        #expect(throws: LauncherProof.Failure.secretSize(31)) { try LauncherProof.proof(secret: [UInt8](repeating: 1, count: 31), challenge: challenge) }
        #expect(throws: LauncherProof.Failure.secretSize(0)) { try LauncherProof.proof(secret: [], challenge: challenge) }
        for nonce in ["", "00", String(repeating: "0", count: 63), String(repeating: "g", count: 64), String(repeating: "0", count: 66)] {
            #expect(throws: LauncherProof.Failure.badNonce) {
                try LauncherProof.proof(secret: [UInt8](repeating: 1, count: 32), challenge: Contract.Challenge(nonce: nonce, connection: "c"))
            }
        }
    }

    @Test func hexBothWays() {
        #expect(Hex.encode([0, 1, 0xab, 0xff]) == "0001abff")
        #expect(Hex.decode("0001ABff") == [0, 1, 0xab, 0xff])
        #expect(Hex.decode("abc") == nil)
        #expect(Hex.decode("zz") == nil)
        #expect(Hex.decode("") == [])
    }

    /// A packaged launcher's `hello`: no development secret, and the proof
    /// of the challenge under the secret read now; it fits the schema.
    @Test func helloAnswersTheChallenge() throws {
        let item = try #require(Self.golden["cases"]?.arrayValue?[1].objectValue)
        let secret = FakeLauncherSecret(.success(bytes(item["secret"]!.stringValue!)))
        let hello = CoreHello(version: "2.0.0", launcherSecret: secret)
        #expect(hello.answersChallenge && hello.developmentSecret == nil)
        #expect(secret.reads == 0)
        let challenge = Contract.Challenge(nonce: item["nonce"]!.stringValue!, connection: item["connection"]!.stringValue!)
        let params = try hello.params(answering: challenge)
        #expect(secret.reads == 1)
        #expect(params == [
            "protocol": [1, 1], "client": "launcher", "version": "2.0.0", "build": "packaged",
            "proof": .string(item["proof"]!.stringValue!),
        ])
        let schema = SchemaCheck.core.root["connection"]?.objectValue?["hello"]?.objectValue?["params"]
        #expect(SchemaCheck.core.validate(schema, params).isEmpty)
        // Without a challenge to answer, nothing is read.
        #expect(hello.params.objectValue?["proof"] == nil)
        #expect(secret.reads == 1)
    }

    @Test func helloSaysWhyItCouldntAnswer() {
        let challenge = Contract.Challenge(nonce: String(repeating: "0", count: 64), connection: "c")
        for failure in [LauncherSecretError.missing, .notAllowed, .unreadable(-25300)] {
            let hello = CoreHello(launcherSecret: FakeLauncherSecret(.failure(failure)))
            #expect(throws: failure) { try hello.params(answering: challenge) }
            #expect(!failure.reason.isEmpty)
        }
        let short = CoreHello(launcherSecret: FakeLauncherSecret(.success([1, 2, 3])))
        #expect(throws: LauncherSecretError.wrongSize(3)) { try short.params(answering: challenge) }
        let whole = CoreHello(launcherSecret: FakeLauncherSecret(.success([UInt8](repeating: 7, count: 32))))
        #expect(throws: LauncherSecretError.badChallenge) {
            try whole.params(answering: Contract.Challenge(nonce: "xyz", connection: "c"))
        }
    }

    /// The development path is as it was: the secret in `dev`, no waiting.
    @Test func developmentHelloIsUnchanged() throws {
        let hello = CoreHello(version: "1", developmentSecret: "s3")
        #expect(!hello.answersChallenge)
        let challenge = Contract.Challenge(nonce: String(repeating: "0", count: 64), connection: "c")
        #expect(try hello.params(answering: challenge) == hello.params)
        #expect(hello.params == ["protocol": [1, 1], "client": "launcher", "version": "1", "build": "development", "dev": "s3"])
    }
}
