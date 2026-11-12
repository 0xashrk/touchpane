import CryptoKit
import Foundation

/// Pairing the Watch with the Mac, and signing every request after it (decision D8).
///
/// The Mac shows a 6-digit code while pairing is open (it closes after a short window or one success). The Watch sends
/// its random nonce with a proof (HMAC of both nonces under the code); the Mac checks it, and both derive the pairing
/// key from the code and both nonces. Every later request carries the Watch's clock, a counter and an HMAC over the
/// method, path, wall-clock time (Unix seconds, only for freshness), counter and body hash, so the Mac rejects
/// unsigned, altered, stale and replayed requests.
/// Live control adds TLS on top (D10): the pairing reply binds the Mac's certificate fingerprint to the pairing key,
/// and the Watch pins it.
public enum Pairing {
    public static func newCode() -> String { String(format: "%06d", Int.random(in: 0...999_999)) }
    public static func newNonce() -> String { Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString() }

    static func codeKey(_ code: String) -> SymmetricKey {
        SymmetricKey(data: SHA256.hash(data: Data("touchpane-code-v1:\(code)".utf8)))
    }

    /// Sent by the Watch to pair: proves it knows the code without sending it.
    public static func proof(code: String, macNonce: String, watchNonce: String) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data("pair|\(macNonce)|\(watchNonce)".utf8), using: codeKey(code)))
            .base64EncodedString()
    }

    public static func proofIsValid(_ proof: String, code: String, macNonce: String, watchNonce: String) -> Bool {
        guard let given = Data(base64Encoded: proof) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(given, authenticating: Data("pair|\(macNonce)|\(watchNonce)".utf8),
                                                      using: codeKey(code))
    }

    /// The pairing key both sides derive after a valid proof.
    public static func key(code: String, macNonce: String, watchNonce: String) -> SymmetricKey {
        let input = SymmetricKey(data: SHA256.hash(data: Data("touchpane-key-v1:\(code)".utf8)))
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: input, salt: Data("\(macNonce)|\(watchNonce)".utf8),
                                      info: Data("touchpane request signing".utf8), outputByteCount: 32)
    }

    public static func keyData(_ key: SymmetricKey) -> Data { key.withUnsafeBytes { Data($0) } }

    /// The Mac's proof, in the pairing reply, that the certificate the Watch saw on this connection is its own: an
    /// HMAC of the fingerprint under the new pairing key. A machine in the middle without the key can't make one for
    /// its own certificate.
    public static func certificateBinding(fingerprint: String, key: SymmetricKey) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data("cert|\(fingerprint)".utf8), using: key)).base64EncodedString()
    }

    public static func certificateBindingIsValid(_ binding: String, fingerprint: String, key: SymmetricKey) -> Bool {
        guard let given = Data(base64Encoded: binding) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(given, authenticating: Data("cert|\(fingerprint)".utf8), using: key)
    }
}

/// The headers on a signed request.
public struct RequestSignature: Sendable, Equatable {
    public static let timeHeader = "X-Touchpane-Time"
    public static let counterHeader = "X-Touchpane-Counter"
    public static let signatureHeader = "X-Touchpane-Signature"

    public var time: Double
    public var counter: Int
    public var mac: String

    public init(time: Double, counter: Int, mac: String) {
        self.time = time
        self.counter = counter
        self.mac = mac
    }

    public static func sign(method: String, path: String, body: Data, time: Double, counter: Int,
                            key: SymmetricKey) -> RequestSignature {
        RequestSignature(time: time, counter: counter, mac: authCode(method, path, body, time, counter, key))
    }

    static func authCode(_ method: String, _ path: String, _ body: Data, _ time: Double, _ counter: Int,
                         _ key: SymmetricKey) -> String {
        let bodyHash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let message = "\(method)|\(path)|\(String(format: "%.3f", time))|\(counter)|\(bodyHash)"
        return Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)).base64EncodedString()
    }
}

/// The Mac's side: checks signatures, freshness and that each counter is used once.
///
/// Counters may arrive slightly out of order: the Watch sends clock exchanges and motion batches on separate
/// connections, so a request numbered n can land after n+1. The verifier remembers the last `window` accepted
/// counters and accepts any new one above the oldest it remembers; anything at or below that floor, or already seen,
/// is a replay.
public struct SignatureVerifier: Sendable {
    public enum Rejection: Error, Equatable { case badSignature, stale, replayed }

    public static let window = 64

    public let key: SymmetricKey
    /// How far the Watch's clock may be from the Mac's, plus delivery time.
    public let allowedSkew: Double
    /// Every counter at or below this is refused.
    private var floor: Int
    private var seen: Set<Int> = []

    /// The highest accepted counter: kept across launches (as the floor after a restart) so a request captured
    /// before a restart can't be replayed after it.
    public var highestCounter: Int { seen.max() ?? floor }

    public init(key: SymmetricKey, allowedSkew: Double = 30, highestCounter: Int = -1) {
        self.key = key
        self.allowedSkew = allowedSkew
        floor = highestCounter
    }

    public mutating func check(method: String, path: String, body: Data, signature: RequestSignature,
                               now: Double) -> Rejection? {
        let expected = RequestSignature.authCode(method, path, body, signature.time, signature.counter, key)
        guard let a = Data(base64Encoded: expected), let b = Data(base64Encoded: signature.mac), a.count == b.count,
              zip(a, b).reduce(0, { $0 | ($1.0 ^ $1.1) }) == 0 else { return .badSignature }
        guard abs(now - signature.time) <= allowedSkew else { return .stale }
        guard signature.counter > floor, !seen.contains(signature.counter) else { return .replayed }
        seen.insert(signature.counter)
        if seen.count > Self.window, let oldest = seen.min() {
            seen.remove(oldest)
            floor = oldest
        }
        return nil
    }
}
