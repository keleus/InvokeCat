import XCTest
@testable import InvokeCatCore

final class ClipboardHistoryWriterTests: XCTestCase {
    func testFlushIncludesLastChangeAndEmptyHistory() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = ClipboardHistoryWriter(url: url)
        let item = ClipboardItem(kind: .text, text: "测试", contentHash: "a")
        func read() throws -> [ClipboardItem] {
            try JSONDecoder().decode([ClipboardItem].self, from: Data(contentsOf: url))
        }
        writer.save([])
        writer.save([item])
        writer.flush()
        XCTAssertEqual(try read(), [item])
        writer.save([item])
        writer.save([])
        writer.flush()
        XCTAssertEqual(try read(), [])
    }

    func testScheduledSaveWithoutFlush() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = ClipboardHistoryWriter(url: url)
        writer.save([])
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: url.path) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(try Data(contentsOf: url), Data("[]".utf8))
    }
}
