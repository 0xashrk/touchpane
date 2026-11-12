import Foundation

/// The Watch to Mac protocol: small JSON bodies over HTTPS on the local network (D10). Paths: `GET /hello`,
/// `POST /pair`, then signed `POST /time`, `POST /batch` and `POST /control` (decision D8).
public enum Wire {
    public static let port: UInt16 = 47300

    public struct Hello: Codable, Sendable, Equatable {
        public var macNonce: String
        public var pairingOpen: Bool
        public init(macNonce: String, pairingOpen: Bool) {
            self.macNonce = macNonce
            self.pairingOpen = pairingOpen
        }
    }

    /// The Mac's answer to a valid pairing: its certificate fingerprint and the binding (see
    /// `Pairing.certificateBinding`).
    public struct PairReply: Codable, Sendable, Equatable {
        public var fingerprint: String
        public var binding: String
        /// The Mac's name, for "Connected to Ash's MacBook Pro" on the Watch and iPhone.
        public var macName: String?
        public init(fingerprint: String, binding: String, macName: String? = nil) {
            self.fingerprint = fingerprint
            self.binding = binding
            self.macName = macName
        }
    }

    /// The Watch's control buttons (spec section 1): arm or stop control, or choose a mode.
    public struct ControlRequest: Codable, Sendable, Equatable {
        public enum Action: String, Codable, Sendable { case arm, disarm, mode }
        public var action: Action
        public var mode: ControlEngine.Mode?
        /// Unix time the button was pressed. A control request older than `maxAge` is refused, so an arm held back on
        /// the network can't switch control on long after the tap (the signature's own window is 30 s).
        public var issuedAt: Double
        public static let maxAge = 2.0

        public init(action: Action, mode: ControlEngine.Mode? = nil, issuedAt: Double = Date().timeIntervalSince1970) {
            self.action = action
            self.mode = mode
            self.issuedAt = issuedAt
        }

        public func isFresh(now: Double) -> Bool { abs(now - issuedAt) <= Self.maxAge }
    }

    /// Control as the Mac sees it, sent back on every control request and batch so the Watch shows the truth.
    /// `lastClick` is the id of the newest click the Mac posted: the Watch buzzes when it changes.
    public struct ControlState: Codable, Sendable, Equatable {
        public var allowedOnMac: Bool
        public var armed: Bool
        public var mode: ControlEngine.Mode
        public var reason: String?
        public var lastClick: Int
        public init(allowedOnMac: Bool, armed: Bool, mode: ControlEngine.Mode, reason: String?, lastClick: Int) {
            self.allowedOnMac = allowedOnMac
            self.armed = armed
            self.mode = mode
            self.reason = reason
            self.lastClick = lastClick
        }
    }

    public struct PairRequest: Codable, Sendable, Equatable {
        public var macNonce: String
        public var watchNonce: String
        public var proof: String
        /// The Watch's name, for the Mac's status ("Ash's Apple Watch").
        public var watchName: String?
        public init(macNonce: String, watchNonce: String, proof: String, watchName: String? = nil) {
            self.macNonce = macNonce
            self.watchNonce = watchNonce
            self.proof = proof
            self.watchName = watchName
        }
    }

    /// `t0` is the Watch's uptime as it sends; `last` is its previous completed exchange, so the Mac can keep its own
    /// estimate of the offset (it never sees `t3` otherwise).
    public struct TimeRequest: Codable, Sendable, Equatable {
        public var t0: Double
        public var last: ClockSync.Exchange?
        /// The Watch's stream session: a new one (Start pressed again, or the Watch restarted and its uptime began
        /// again) means the old clock estimate no longer applies.
        public var session: String?
        public init(t0: Double, last: ClockSync.Exchange?, session: String? = nil) {
            self.t0 = t0
            self.last = last
            self.session = session
        }
    }

    public struct TimeReply: Codable, Sendable, Equatable {
        public var t1: Double
        public var t2: Double
        public init(t1: Double, t2: Double) {
            self.t1 = t1
            self.t2 = t2
        }
    }

    public struct Problem: Codable, Sendable, Equatable {
        public var error: String
        public init(_ error: String) { self.error = error }
    }
}

/// The Mac only talks to devices on the local network (D8): private IPv4 ranges, link-local, loopback, IPv6 unique
/// local and link-local. Anything else is refused before any parsing.
public enum NetworkScope {
    public static func isLocal(_ host: String) -> Bool {
        var h = host.lowercased()
        if h.hasPrefix("::ffff:") { h = String(h.dropFirst(7)) }  // IPv4 mapped into IPv6
        if let percent = h.firstIndex(of: "%") { h = String(h[..<percent]) }  // fe80::1%en0
        let parts = h.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4, h.split(separator: ".").count == 4, parts.allSatisfy({ (0...255).contains($0) }) {
            switch (parts[0], parts[1]) {
            case (10, _), (127, _), (192, 168), (169, 254): return true
            case (172, 16...31): return true
            default: return false
            }
        }
        guard h.contains(":") else { return false }
        return h == "::1" || h.hasPrefix("fe8") || h.hasPrefix("fe9") || h.hasPrefix("fea") || h.hasPrefix("feb")
            || h.hasPrefix("fc") || h.hasPrefix("fd")
    }
}
