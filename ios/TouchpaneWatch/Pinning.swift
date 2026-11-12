import Foundation
import Security
import TouchpaneLogic

/// Server trust for the Mac's self-signed certificate (D10). Once paired, only the pinned SHA-256 is accepted. While
/// pairing (nothing pinned yet) any certificate is accepted for that one exchange, and the fingerprint actually seen is
/// recorded so the Mac's signed pairing reply can confirm it before it's pinned.
final class PinningDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var pinned: String?
    private var seen: String?
    private var rejected = false

    init(pinned: String?) { self.pinned = pinned }

    func pin(_ fingerprint: String?) { lock.withLock { pinned = fingerprint } }

    /// The fingerprint presented on the latest connection.
    var lastSeen: String? { lock.withLock { seen } }

    /// True once after a connection was refused because its certificate didn't match the pin. A request cancelled
    /// for any other reason (the app suspended, the stream stopped) also fails as "cancelled"; only this tells them
    /// apart (the Watch said "certificate changed" when it hadn't, 12 Nov).
    func takeRejection() -> Bool {
        lock.withLock {
            defer { rejected = false }
            return rejected
        }
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let fingerprint = SelfSignedCertificate.fingerprint(SecCertificateCopyData(leaf) as Data)
        let accept: Bool = lock.withLock {
            seen = fingerprint
            let ok = pinned.map { $0 == fingerprint } ?? true
            if !ok { rejected = true }
            return ok
        }
        completionHandler(accept ? .useCredential : .cancelAuthenticationChallenge, accept ? URLCredential(trust: trust) : nil)
    }
}
