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

    init(pinned: String?) { self.pinned = pinned }

    func pin(_ fingerprint: String?) { lock.withLock { pinned = fingerprint } }

    /// The fingerprint presented on the latest connection.
    var lastSeen: String? { lock.withLock { seen } }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let fingerprint = SelfSignedCertificate.fingerprint(SecCertificateCopyData(leaf) as Data)
        let accept: Bool = lock.withLock {
            seen = fingerprint
            return pinned.map { $0 == fingerprint } ?? true
        }
        completionHandler(accept ? .useCredential : .cancelAuthenticationChallenge, accept ? URLCredential(trust: trust) : nil)
    }
}
