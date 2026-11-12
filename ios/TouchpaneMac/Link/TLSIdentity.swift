import CryptoKit
import Foundation
import Security
import TouchpaneLogic

/// The Mac's TLS identity (D10): a P-256 key made in the login Keychain (it never leaves it) and a self-signed
/// certificate for it, made once and reused. The Watch pins the certificate's SHA-256 at pairing.
enum TLSIdentity {
    private static let label = "Touchpane local TLS"
    private static let tag = Data("dev.ashrk.TouchpaneMac.tls".utf8)

    struct Loaded {
        let identity: SecIdentity
        let fingerprint: String
    }

    enum Failure: Error, LocalizedError {
        case keychain(String)
        var errorDescription: String? { if case let .keychain(s) = self { s } else { nil } }
    }

    static func loadOrCreate() throws -> Loaded {
        if let found = find() { return found }
        try create()
        guard let made = find() else { throw Failure.keychain("the new TLS identity isn't in the Keychain") }
        return made
    }

    /// By our certificate's label, then the identity for it: an identity search by label can match other identities
    /// (it returned the Apple Development signing identity when tried).
    private static func find() -> Loaded? {
        let query: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecAttrLabel: label, kSecReturnRef: true,
                                      kSecMatchLimit: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let item,
              CFGetTypeID(item) == SecCertificateGetTypeID() else { return nil }
        let cert = item as! SecCertificate
        var identity: SecIdentity?
        guard SecIdentityCreateWithCertificate(nil, cert, &identity) == errSecSuccess, let identity else { return nil }
        return Loaded(identity: identity, fingerprint: SelfSignedCertificate.fingerprint(SecCertificateCopyData(cert) as Data))
    }

    private static func create() throws {
        // Leftovers from a half-finished earlier attempt would make the identity ambiguous.
        SecItemDelete([kSecClass: kSecClassKey, kSecAttrApplicationTag: tag] as CFDictionary)
        SecItemDelete([kSecClass: kSecClassCertificate, kSecAttrLabel: label] as CFDictionary)

        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256,
            kSecPrivateKeyAttrs: [kSecAttrIsPermanent: true, kSecAttrLabel: label, kSecAttrApplicationTag: tag],
        ]
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let x963 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw Failure.keychain("couldn't make the TLS key: \(error?.takeRetainedValue().localizedDescription ?? "unknown")")
        }
        let der = try SelfSignedCertificate.make(
            // The login Keychain labels a certificate with its common name, which `find` searches by.
            commonName: label, publicKeyX963: x963,
            serial: Data((0..<16).map { _ in UInt8.random(in: 0...255) }), notBefore: .now.addingTimeInterval(-86_400),
            days: 3650) { tbs in
            var e: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(privateKey, .ecdsaSignatureMessageX962SHA256, tbs as CFData, &e) as Data? else {
                throw Failure.keychain("couldn't sign the certificate")
            }
            return sig
        }
        guard let cert = SecCertificateCreateWithData(nil, der as CFData) else {
            throw Failure.keychain("the certificate didn't parse")
        }
        let status = SecItemAdd([kSecClass: kSecClassCertificate, kSecValueRef: cert, kSecAttrLabel: label] as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw Failure.keychain("couldn't store the certificate (\(status))")
        }
    }
}
