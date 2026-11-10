import Foundation
import Testing
@testable import TouchpaneLogic

/// Guards `ios/Touchpane/Resources/whats-new.json`: every install's note is complete, dated and newest-first, and the
/// newest matches `MARKETING_VERSION` in `ios/project.yml`.
struct ReleaseNotesTests {
    private static let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../..")
    private static var notes: [ReleaseNote] {
        get throws { try ReleaseNote.decode(Data(contentsOf: ios.appending(path: "Touchpane/Resources/whats-new.json"))) }
    }

    private static var appVersion: String {
        let yml = try! String(contentsOf: ios.appending(path: "project.yml"), encoding: .utf8)
        let line = yml.split(separator: "\n").first { $0.contains("MARKETING_VERSION:") }!
        return line.split(separator: "\"")[1].description
    }

    @Test func notesFileIsValid() throws {
        #expect(ReleaseNote.problems(try Self.notes, appVersion: Self.appVersion) == [])
    }

    @Test func aMissingNoteForThisVersionIsCaught() throws {
        #expect(ReleaseNote.problems(try Self.notes, appVersion: "99.0.0").contains { $0.contains("add a note") })
    }

    @Test func versionsCompareNumerically() {
        #expect(ReleaseNote.compare("0.10.0", "0.9.1") == .orderedDescending)
        #expect(ReleaseNote.compare("0.9.1", "0.9.1") == .orderedSame)
    }
}
