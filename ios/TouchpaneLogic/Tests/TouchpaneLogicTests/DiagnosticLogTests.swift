import Foundation
import Testing
@testable import TouchpaneLogic

struct DiagnosticLogTests {
    @Test func keepsTheNewestLinesInOrder() throws {
        let name = "test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let log = DiagnosticLog(defaults: defaults)
        for i in 0..<(DiagnosticLog.limit + 5) { log.add("step \(i)") }
        #expect(log.lines.count == DiagnosticLog.limit)
        #expect(log.lines.first!.hasSuffix("step 5") && log.lines.last!.hasSuffix("step \(DiagnosticLog.limit + 4)"))
    }
}
