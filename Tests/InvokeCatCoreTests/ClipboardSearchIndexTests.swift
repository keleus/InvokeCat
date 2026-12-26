import XCTest
@testable import InvokeCatCore

final class ClipboardSearchIndexTests: XCTestCase {
    func testCachedSearchMatchesOriginalOrderingAndFilters() async throws {
        let index = ClipboardSearchIndex()
        var items = [
            ClipboardItem(kind: .text, text: "发票 receipt", sourceAppName: "微信", isPinned: true, contentHash: "a"),
            ClipboardItem(kind: .file, filePaths: ["/tmp/发票.pdf"], contentHash: "b"),
            ClipboardItem(kind: .text, text: "Receipt", contentHash: "c")
        ]
        for raw in ["", "fp", "fapiao", "fp receipt", "APP=wx", "pin=true fp", "type=file fp", "receipt", "xyz"] {
            let query = ClipboardSearchQuery.parse(raw)
            let results = try await index.filter(items, query: query)
            XCTAssertEqual(results, query.filter(items), raw)
        }
        items[0].isPinned = false
        let results = try await index.filter(items, query: .parse("pin=true fp"))
        XCTAssertTrue(results.isEmpty)
    }

    func testPreviewBoundsLongTextWithoutChangingContent() {
        let text = "  第一行\r\n第二行\n" + String(repeating: "🥝", count: 10000)
        let item = ClipboardItem(kind: .text, text: text, contentHash: "preview")
        XCTAssertTrue(item.previewTitle.hasPrefix("第一行 ↵ 第二行 ↵ "))
        XCTAssertEqual(item.previewTitle.count, 120)
        XCTAssertEqual(item.text, text)
    }

    func testCancelledSearchDoesNotReturnPartialResults() async throws {
        let index = ClipboardSearchIndex()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await index.filter([], query: .parse("fp"))
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }
}
