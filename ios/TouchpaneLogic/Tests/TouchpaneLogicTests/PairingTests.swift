import Foundation
import Testing
@testable import TouchpaneLogic

struct PairingTests {
    let mac = Pairing.newNonce(), watch = Pairing.newNonce()

    @Test func theRightCodePairsAndBothSidesGetTheSameKey() {
        let proof = Pairing.proof(code: "123456", macNonce: mac, watchNonce: watch)
        #expect(Pairing.proofIsValid(proof, code: "123456", macNonce: mac, watchNonce: watch))
        #expect(!Pairing.proofIsValid(proof, code: "123457", macNonce: mac, watchNonce: watch))
        #expect(!Pairing.proofIsValid(proof, code: "123456", macNonce: Pairing.newNonce(), watchNonce: watch))
        #expect(Pairing.keyData(Pairing.key(code: "123456", macNonce: mac, watchNonce: watch))
                == Pairing.keyData(Pairing.key(code: "123456", macNonce: mac, watchNonce: watch)))
        #expect(Pairing.newCode().count == 6)
    }

    @Test func signedRequestsAreCheckedForTamperingAgeAndReplay() {
        let key = Pairing.key(code: "000111", macNonce: mac, watchNonce: watch)
        var verifier = SignatureVerifier(key: key)
        let body = Data("{\"samples\":[]}".utf8)
        let s1 = RequestSignature.sign(method: "POST", path: "/batch", body: body, time: 1000, counter: 1, key: key)
        #expect(verifier.check(method: "POST", path: "/batch", body: body, signature: s1, now: 1000.2) == nil)
        #expect(verifier.check(method: "POST", path: "/batch", body: body, signature: s1, now: 1000.3) == .replayed)
        let s2 = RequestSignature.sign(method: "POST", path: "/batch", body: body, time: 1001, counter: 2, key: key)
        #expect(verifier.check(method: "POST", path: "/batch", body: Data("{}".utf8), signature: s2, now: 1001) == .badSignature)
        #expect(verifier.check(method: "POST", path: "/other", body: body, signature: s2, now: 1001) == .badSignature)
        #expect(verifier.check(method: "POST", path: "/batch", body: body, signature: s2, now: 1100) == .stale)
        let other = Pairing.key(code: "999999", macNonce: mac, watchNonce: watch)
        let forged = RequestSignature.sign(method: "POST", path: "/batch", body: body, time: 1002, counter: 3, key: other)
        #expect(verifier.check(method: "POST", path: "/batch", body: body, signature: forged, now: 1002) == .badSignature)
    }
}
