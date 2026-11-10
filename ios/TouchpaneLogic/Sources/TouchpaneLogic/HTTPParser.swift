import Foundation

/// Reads one HTTP/1.1 request from the front of a buffer, for the Mac's listener. Strict, because it runs before
/// authentication: anything malformed is `.invalid` (the connection is closed), never a crash.
public enum HTTPParser {
    public static let maxHeaderBytes = 8 * 1024
    public static let maxBodyBytes = 1 << 20

    public struct Request: Sendable, Equatable {
        public let method: String
        public let path: String
        /// Lowercased names.
        public let headers: [String: String]
        public let body: Data
    }

    public enum Result: Sendable, Equatable {
        case incomplete
        case invalid(String)
        /// The request and whatever followed it (a pipelined next request).
        case request(Request, rest: Data)
    }

    public static func parse(_ buffer: Data) -> Result {
        let data = Data(buffer)  // zero-based indices
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeaderBytes ? .invalid("header too large") : .incomplete
        }
        guard end.lowerBound <= maxHeaderBytes else { return .invalid("header too large") }
        guard let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return .invalid("header not UTF-8") }
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, ["GET", "POST"].contains(first[0]), first[1].hasPrefix("/"), first[2] == "HTTP/1.1" else {
            return .invalid("bad request line")
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return .invalid("bad header") }
            let name = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let existing = headers[name], name == "content-length", existing != value { return .invalid("conflicting length") }
            headers[name] = value
        }
        if headers["transfer-encoding"] != nil { return .invalid("chunked bodies aren't accepted") }
        let length: Int
        if let raw = headers["content-length"] {
            guard !raw.isEmpty, raw.allSatisfy(\.isASCII), raw.allSatisfy(\.isNumber), let n = Int(raw) else {
                return .invalid("bad length")
            }
            guard n <= maxBodyBytes else { return .invalid("body too large") }
            length = n
        } else {
            length = 0
        }
        let bodyStart = end.upperBound
        guard data.count - bodyStart >= length else { return .incomplete }
        let request = Request(method: String(first[0]), path: String(first[1]), headers: headers,
                              body: data.subdata(in: bodyStart..<(bodyStart + length)))
        return .request(request, rest: data.subdata(in: (bodyStart + length)..<data.count))
    }
}
