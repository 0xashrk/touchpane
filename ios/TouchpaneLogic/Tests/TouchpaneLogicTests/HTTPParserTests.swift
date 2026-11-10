import Foundation
import Testing
@testable import TouchpaneLogic

/// The parser runs before authentication on the Mac's open port: nothing a stranger on the network sends may crash it.
struct HTTPParserTests {
    func parse(_ s: String) -> HTTPParser.Result { HTTPParser.parse(Data(s.utf8)) }

    @Test func aRequestAndAPipelinedOneAreSeparated() {
        let two = "POST /batch HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}GET /hello HTTP/1.1\r\n\r\n"
        guard case let .request(first, rest) = parse(two) else { Issue.record("no request"); return }
        #expect(first.method == "POST" && first.path == "/batch" && first.body == Data("{}".utf8))
        guard case let .request(second, tail) = HTTPParser.parse(rest) else { Issue.record("no second"); return }
        #expect(second.method == "GET" && second.path == "/hello" && second.body.isEmpty && tail.isEmpty)
    }

    @Test func partsStillArrivingAreIncomplete() {
        #expect(parse("POST /batch HTTP/1.1\r\nContent-Len") == .incomplete)
        #expect(parse("POST /batch HTTP/1.1\r\nContent-Length: 10\r\n\r\n{\"a\"") == .incomplete)
    }

    @Test(arguments: [
        "POST /batch HTTP/1.1\r\nContent-Length: -1\r\n\r\n",
        "POST /batch HTTP/1.1\r\nContent-Length: +5\r\n\r\nhello",
        "POST /batch HTTP/1.1\r\nContent-Length: abc\r\n\r\n",
        "POST /batch HTTP/1.1\r\nContent-Length: 99999999999999999999\r\n\r\n",
        "POST /batch HTTP/1.1\r\nContent-Length: 2000000\r\n\r\n",
        "POST /batch HTTP/1.1\r\nContent-Length: 2\r\nContent-Length: 3\r\n\r\n{}",
        "POST /batch HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n",
        "DELETE /batch HTTP/1.1\r\n\r\n",
        "POST batch HTTP/1.1\r\n\r\n",
        "POST /batch HTTP/1.0 extra\r\n\r\n",
        "POST /batch HTTP/1.1\r\nno colon here\r\n\r\n",
    ])
    func malformedRequestsAreRejected(_ raw: String) {
        guard case .invalid = parse(raw) else { Issue.record("accepted: \(raw.prefix(60))"); return }
    }

    @Test func endlessHeadersAreCutOff() {
        let flood = "POST /batch HTTP/1.1\r\nX: " + String(repeating: "a", count: HTTPParser.maxHeaderBytes + 10)
        #expect(parse(flood) == .invalid("header too large"))
    }

    @Test func aSliceOfABiggerBufferParsesTheSame() {
        let whole = Data("xxGET /hello HTTP/1.1\r\n\r\n".utf8)
        guard case .request = HTTPParser.parse(whole.dropFirst(2)) else { Issue.record("slice failed"); return }
    }
}
