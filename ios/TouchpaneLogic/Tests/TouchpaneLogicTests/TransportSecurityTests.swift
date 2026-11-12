import CryptoKit
import Foundation
import Security
import Testing
@testable import TouchpaneLogic

struct CertificateTests {
    @Test func theCertificateParsesAndItsSignatureVerifiesWithItsOwnKey() throws {
        let key = P256.Signing.PrivateKey()
        let der = try SelfSignedCertificate.make(
            commonName: "Touchpane Mac", publicKeyX963: key.publicKey.x963Representation, serial: Data([0x9A, 1, 2, 3]),
            notBefore: Date(timeIntervalSince1970: 1_800_000_000), days: 3650) { tbs in
            try key.signature(for: tbs).derRepresentation
        }
        let cert = try #require(SecCertificateCreateWithData(nil, der as CFData))
        #expect(SecCertificateCopySubjectSummary(cert) as String? == "Touchpane Mac")
        let publicKey = try #require(SecCertificateCopyKey(cert))
        #expect(SecKeyCopyExternalRepresentation(publicKey, nil) as Data? == key.publicKey.x963Representation)

        #expect(try signatureVerifies(der, key.publicKey))
    }

    @Test func aTamperedCertificateFailsItsOwnSignature() throws {
        let key = P256.Signing.PrivateKey()
        var der = try SelfSignedCertificate.make(
            commonName: "Touchpane Mac", publicKeyX963: key.publicKey.x963Representation, serial: Data([1]),
            notBefore: Date(timeIntervalSince1970: 1_800_000_000), days: 30) { try key.signature(for: $0).derRepresentation }
        let at = der.firstRange(of: Data("Touchpane".utf8))!.lowerBound
        der[at] = UInt8(ascii: "X")
        #expect(try !signatureVerifies(der, key.publicKey))
    }

    /// Splits Certificate ::= SEQUENCE { tbs, algorithm, BIT STRING signature } and checks the signature over tbs.
    func signatureVerifies(_ der: Data, _ key: P256.Signing.PublicKey) throws -> Bool {
        let bytes = [UInt8](der)
        func element(at i: Int) -> (start: Int, content: Int, end: Int) {
            var len = Int(bytes[i + 1]), header = 2
            if len & 0x80 != 0 {
                let n = len & 0x7F
                len = bytes[(i + 2)..<(i + 2 + n)].reduce(0) { $0 << 8 | Int($1) }
                header += n
            }
            return (i, i + header, i + header + len)
        }
        let outer = element(at: 0)
        let tbs = element(at: outer.content)
        let alg = element(at: tbs.end)
        let sig = element(at: alg.end)
        let signature = try P256.Signing.ECDSASignature(derRepresentation: Data(bytes[(sig.content + 1)..<sig.end]))
        return key.isValidSignature(signature, for: Data(bytes[tbs.start..<tbs.end]))
    }
    @Test func derLengthsAndIntegersFollowTheRules() {
        #expect(DER.tlv(0x04, Data(count: 200)).prefix(3) == Data([0x04, 0x81, 200]))
        #expect(DER.tlv(0x04, Data(count: 300)).prefix(4) == Data([0x04, 0x82, 0x01, 0x2C]))
        #expect(DER.integer(Data([0x00, 0x80])) == Data([0x02, 0x02, 0x00, 0x80]))
        #expect(DER.oid([1, 2, 840, 10045, 2, 1]) == Data([0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]))
    }
}

struct PinningTests {
    @Test func onlyTheKeyHolderCanBindACertificate() {
        let key = Pairing.key(code: "123456", macNonce: "m", watchNonce: "w")
        let other = Pairing.key(code: "654321", macNonce: "m", watchNonce: "w")
        let binding = Pairing.certificateBinding(fingerprint: "aa", key: key)
        #expect(Pairing.certificateBindingIsValid(binding, fingerprint: "aa", key: key))
        #expect(!Pairing.certificateBindingIsValid(binding, fingerprint: "bb", key: key))  // a swapped certificate
        #expect(!Pairing.certificateBindingIsValid(Pairing.certificateBinding(fingerprint: "bb", key: other),
                                                   fingerprint: "bb", key: key))
    }

    @Test func aRestartedMacStillRefusesARequestItAcceptedBefore() {
        let key = SymmetricKey(size: .bits256)
        let sig = RequestSignature.sign(method: "POST", path: "/control", body: Data("{}".utf8), time: 1000, counter: 7, key: key)
        var before = SignatureVerifier(key: key)
        #expect(before.check(method: "POST", path: "/control", body: Data("{}".utf8), signature: sig, now: 1001) == nil)
        var after = SignatureVerifier(key: key, highestCounter: before.highestCounter)
        #expect(after.check(method: "POST", path: "/control", body: Data("{}".utf8), signature: sig, now: 1002) == .replayed)
    }

    @Test func controlMessagesRoundTrip() throws {
        let state = Wire.ControlState(allowedOnMac: true, armed: false, mode: .scroll, reason: "Motion stopped arriving",
                                      lastClick: 4)
        let ack = BatchAck(through: 9, control: state)
        #expect(try JSONDecoder().decode(BatchAck.self, from: JSONEncoder().encode(ack)) == ack)
        let old = try JSONDecoder().decode(BatchAck.self, from: Data(#"{"through":3}"#.utf8))
        #expect(old.control == nil)
        let req = Wire.ControlRequest(action: .mode, mode: .zoom, issuedAt: 1000)
        #expect(try JSONDecoder().decode(Wire.ControlRequest.self, from: JSONEncoder().encode(req)) == req)
    }

    @Test func aDelayedArmIsRefusedEvenThoughItsSignatureIsStillValid() {
        let arm = Wire.ControlRequest(action: .arm, issuedAt: 1000)
        #expect(arm.isFresh(now: 1001.5))
        #expect(!arm.isFresh(now: 1003))  // held back 3 s: within the 30 s signature window, but refused
        #expect(!arm.isFresh(now: 997))   // from the future
    }

    @Test func requestsArrivingSlightlyOutOfOrderAreAcceptedButNeverTwice() {
        let key = SymmetricKey(size: .bits256)
        var v = SignatureVerifier(key: key)
        func check(_ counter: Int) -> SignatureVerifier.Rejection? {
            let sig = RequestSignature.sign(method: "POST", path: "/batch", body: Data(), time: 1000, counter: counter, key: key)
            return v.check(method: "POST", path: "/batch", body: Data(), signature: sig, now: 1000)
        }
        #expect(check(11) == nil)
        #expect(check(10) == nil)  // the clock exchange sent just before, landing after
        #expect(check(10) == .replayed && check(11) == .replayed)
        for c in 12..<(12 + SignatureVerifier.window) { #expect(check(c) == nil) }
        #expect(check(9) == .replayed)  // below everything remembered
        #expect(v.highestCounter == 11 + SignatureVerifier.window)
    }
}
