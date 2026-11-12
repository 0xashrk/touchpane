import CryptoKit
import Foundation

/// A minimal self-signed X.509 v3 certificate for the Mac's TLS listener (decision D10): P-256 key, ECDSA with
/// SHA-256. Nobody trusts it through a CA; the Watch pins its SHA-256 at pairing time. Built here as DER because
/// macOS has no public API that makes one.
public enum SelfSignedCertificate {
    /// The DER of a certificate for `publicKey` (X9.63, 65 bytes), signed by `sign` (DER ECDSA signature over the
    /// bytes it's given, SHA-256 inside). Valid from `notBefore` for `days`.
    public static func make(commonName: String, publicKeyX963: Data, serial: Data, notBefore: Date, days: Int,
                            sign: (Data) throws -> Data) rethrows -> Data {
        let algorithm = DER.sequence([DER.oid([1, 2, 840, 10045, 4, 3, 2])])  // ecdsa-with-SHA256
        let name = DER.sequence([DER.set([DER.sequence([DER.oid([2, 5, 4, 3]), DER.utf8(commonName)])])])
        let validity = DER.sequence([DER.time(notBefore), DER.time(notBefore.addingTimeInterval(Double(days) * 86_400))])
        let spki = DER.sequence([
            DER.sequence([DER.oid([1, 2, 840, 10045, 2, 1]), DER.oid([1, 2, 840, 10045, 3, 1, 7])]),  // EC, P-256
            DER.bitString(publicKeyX963),
        ])
        // Extensions: basicConstraints CA:false (critical), keyUsage digitalSignature (critical), extendedKeyUsage
        // serverAuth.
        let extensions = DER.explicit(3, DER.sequence([
            DER.sequence([DER.oid([2, 5, 29, 19]), DER.boolean(true), DER.octetString(DER.sequence([]))]),
            DER.sequence([DER.oid([2, 5, 29, 15]), DER.boolean(true), DER.octetString(DER.bitString(Data([0x80]), unused: 7))]),
            DER.sequence([DER.oid([2, 5, 29, 37]), DER.octetString(DER.sequence([DER.oid([1, 3, 6, 1, 5, 5, 7, 3, 1])]))]),
        ]))
        let tbs = DER.sequence([
            DER.explicit(0, DER.integer(Data([2]))),  // v3
            DER.integer(serial),
            algorithm, name, validity, name, spki, extensions,
        ])
        return DER.sequence([tbs, algorithm, DER.bitString(try sign(tbs))])
    }

    /// Lower-case hex SHA-256 of the certificate's DER: what the Watch pins.
    public static func fingerprint(_ der: Data) -> String { SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined() }
}

/// Just enough DER for the certificate above.
enum DER {
    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let n = content.count
        if n < 0x80 {
            out.append(UInt8(n))
        } else {
            let bytes = withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) }.drop { $0 == 0 }
            out.append(0x80 | UInt8(bytes.count))
            out.append(contentsOf: bytes)
        }
        out.append(content)
        return out
    }

    static func sequence(_ items: [Data]) -> Data { tlv(0x30, items.reduce(Data(), +)) }
    static func set(_ items: [Data]) -> Data { tlv(0x31, items.reduce(Data(), +)) }
    static func explicit(_ n: UInt8, _ content: Data) -> Data { tlv(0xA0 | n, content) }
    static func boolean(_ v: Bool) -> Data { tlv(0x01, Data([v ? 0xFF : 0x00])) }
    static func octetString(_ d: Data) -> Data { tlv(0x04, d) }
    static func utf8(_ s: String) -> Data { tlv(0x0C, Data(s.utf8)) }
    static func bitString(_ d: Data, unused: UInt8 = 0) -> Data { tlv(0x03, Data([unused]) + d) }

    /// Positive integer from big-endian bytes: leading zeros trimmed, a zero added if the top bit is set.
    static func integer(_ bytes: Data) -> Data {
        var b = Data(bytes.drop { $0 == 0 })
        if b.isEmpty { b = Data([0]) }
        if b.first! & 0x80 != 0 { b.insert(0, at: 0) }
        return tlv(0x02, b)
    }

    static func oid(_ arcs: [UInt]) -> Data {
        var out = Data([UInt8(arcs[0] * 40 + arcs[1])])
        for arc in arcs.dropFirst(2) {
            var chunk = [UInt8(arc & 0x7F)]
            var v = arc >> 7
            while v > 0 {
                chunk.insert(UInt8(v & 0x7F) | 0x80, at: 0)
                v >>= 7
            }
            out.append(contentsOf: chunk)
        }
        return tlv(0x06, out)
    }

    /// UTCTime before 2050, GeneralizedTime after (RFC 5280).
    static func time(_ date: Date) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        let year = Calendar(identifier: .gregorian).dateComponents(in: f.timeZone, from: date).year ?? 2026
        f.dateFormat = year < 2050 ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'"
        return tlv(year < 2050 ? 0x17 : 0x18, Data(f.string(from: date).utf8))
    }
}
