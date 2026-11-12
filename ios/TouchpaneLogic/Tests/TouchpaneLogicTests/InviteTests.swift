import Foundation
import Testing
@testable import TouchpaneLogic

struct InviteTests {
    let invite = PairingInvite(hosts: ["192.168.1.20", "10.0.0.5"], port: 47300, secret: PairingInvite.newSecret(),
                               fingerprint: String(repeating: "ab", count: 32), expires: 2_000)

    @Test func anInviteSurvivesTheQRCode() {
        #expect(PairingInvite.parse(invite.url, now: 1_000) == invite)
        #expect(invite.url.hasPrefix("touchpane://pair?d=") && !invite.url.contains("+"))
    }

    @Test func expiredForeignOrMalformedInvitesAreRefused() {
        #expect(PairingInvite.parse(invite.url, now: 2_001) == nil)
        #expect(PairingInvite.parse("https://example.com/pair?d=x", now: 0) == nil)
        #expect(PairingInvite.parse("touchpane://pair?d=%%%", now: 0) == nil)
        var public_ = invite
        public_.hosts = ["8.8.8.8"]  // never send the secret off the local network
        #expect(PairingInvite.parse(public_.url, now: 1_000) == nil)
        var short = invite
        short.secret = "123456"
        #expect(PairingInvite.parse(short.url, now: 1_000) == nil)
    }

    @Test func theSecretIsLongAndRandom() {
        let a = PairingInvite.newSecret(), b = PairingInvite.newSecret()
        #expect(a.count == 22 && a != b)
    }
}
