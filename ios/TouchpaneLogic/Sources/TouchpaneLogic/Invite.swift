import Foundation

/// Pairing by QR code (D11): the Mac shows a code holding its addresses, a long one-time secret and its TLS
/// certificate fingerprint. The iPhone scans it and passes it to the Watch, which pairs without typing anything. The
/// secret is too long to guess offline (unlike the 6-digit code typed by hand), and the fingerprint comes from the
/// Mac's screen, so the Watch pins the right certificate even with a machine in the middle.
public struct PairingInvite: Codable, Sendable, Equatable {
    public static let scheme = "touchpane"

    /// The Mac's local IPv4 addresses, most likely first.
    public var hosts: [String]
    public var port: UInt16
    /// One-time pairing secret, used in place of the typed code.
    public var secret: String
    /// SHA-256 of the Mac's TLS certificate, lower-case hex.
    public var fingerprint: String
    /// Unix time after which the Mac no longer accepts the secret.
    public var expires: Double

    public init(hosts: [String], port: UInt16, secret: String, fingerprint: String, expires: Double) {
        self.hosts = hosts
        self.port = port
        self.secret = secret
        self.fingerprint = fingerprint
        self.expires = expires
    }

    /// 128 random bits, URL-safe base64 without padding.
    public static func newSecret() -> String {
        Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// `touchpane://pair?d=<base64url JSON>`: what the QR code holds.
    public var url: String {
        let json = (try? JSONEncoder().encode(self)) ?? Data()
        let d = json.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "\(Self.scheme)://pair?d=\(d)"
    }

    /// Nil for anything that isn't a well-formed, unexpired invite with local addresses only.
    public static func parse(_ text: String, now: Double) -> PairingInvite? {
        guard let components = URLComponents(string: text), components.scheme == scheme, components.host == "pair",
              var d = components.queryItems?.first(where: { $0.name == "d" })?.value, d.count < 4096 else { return nil }
        d = d.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        d += String(repeating: "=", count: (4 - d.count % 4) % 4)
        guard let data = Data(base64Encoded: d), let invite = try? JSONDecoder().decode(PairingInvite.self, from: data),
              !invite.hosts.isEmpty, invite.hosts.count <= 8, invite.hosts.allSatisfy(NetworkScope.isLocal),
              invite.secret.count >= 20, invite.fingerprint.count == 64,
              invite.fingerprint.allSatisfy({ $0.isHexDigit && !$0.isUppercase }), invite.expires > now else { return nil }
        return invite
    }
}
