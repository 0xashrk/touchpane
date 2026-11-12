import Foundation
import Network
import TouchpaneLogic

/// A minimal HTTP/1.1 server over TLS on the local network (Network.framework, D10): one request at a time per
/// connection, kept alive so each Watch batch doesn't pay for a new handshake. Refuses anything not from a local
/// address.
final class HTTPServer: @unchecked Sendable {
    struct Request: Sendable {
        let method: String
        let path: String
        let headers: [String: String]  // lowercased names
        let body: Data
        /// Mac uptime when the request was fully read (the clock sync's t1).
        let receivedAt: Double
    }

    struct Response: Sendable {
        var status: Int
        var body: Data

        static func json<T: Encodable>(_ value: T, status: Int = 200) -> Response {
            Response(status: status, body: (try? JSONEncoder().encode(value)) ?? Data())
        }

        static func problem(_ status: Int, _ message: String) -> Response { json(Wire.Problem(message), status: status) }
    }

    typealias Handler = @Sendable (Request) async -> Response

    private let listener: NWListener
    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.ashrk.touchpane.http")

    init(port: UInt16, identity: SecIdentity, handler: @escaping Handler) throws {
        let tls = NWProtocolTLS.Options()
        guard let secIdentity = sec_identity_create(identity) else { throw TLSIdentity.Failure.keychain("unusable TLS identity") }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        parameters.allowLocalEndpointReuse = true
        listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        self.handler = handler
    }

    func start(onState: @escaping @Sendable (String) -> Void) {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: onState("Listening on port \(Wire.port)")
            case let .failed(error): onState("Listener failed: \(error.localizedDescription)")
            case .waiting(let error): onState("Waiting: \(error.localizedDescription)")
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    private func accept(_ connection: NWConnection) {
        guard case let .hostPort(host, _) = connection.endpoint, NetworkScope.isLocal("\(host)") else {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPParser.parse(buffer) {
            case let .request(parsed, rest):
                let request = Request(method: parsed.method, path: parsed.path, headers: parsed.headers, body: parsed.body,
                                      receivedAt: ProcessInfo.processInfo.systemUptime)
                Task {
                    let response = await self.handler(request)
                    self.send(response, on: connection) { self.receive(on: connection, buffer: rest) }
                }
            case .invalid:
                connection.cancel()
            case .incomplete:
                if error != nil || isComplete { connection.cancel() } else { self.receive(on: connection, buffer: buffer) }
            }
        }
    }

    private func send(_ response: Response, on connection: NWConnection, then next: @escaping @Sendable () -> Void) {
        let reason = response.status == 200 ? "OK" : "Error"
        var data = Data("HTTP/1.1 \(response.status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(response.body.count)\r\nConnection: keep-alive\r\n\r\n".utf8)
        data.append(response.body)
        connection.send(content: data, completion: .contentProcessed { error in
            if error == nil { next() } else { connection.cancel() }
        })
    }
}
