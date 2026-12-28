import XCTest
@testable import InvokeCatCore

final class HostsStoreTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var catalog: URL { directory.appendingPathComponent("hosts.json") }
    private var hosts: URL { directory.appendingPathComponent("hosts") }
    private let original = Data("# 本机\r\n127.0.0.1 localhost\r\n::1 localhost\r\n".utf8)
    private let first = HostsGroup(name: "开发", content: "127.0.0.1 api.test web.test # 本地")
    private let second = HostsGroup(name: "测试", content: "::1\tpreview.test")
    private var writes = 0

    private var store: HostsStore {
        HostsStore(catalog: catalog, hosts: hosts) { before, after in
            XCTAssertEqual(try Data(contentsOf: self.hosts), before)
            self.writes += 1
            try after.write(to: self.hosts, options: .atomic)
        }
    }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try original.write(to: hosts)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testEnableSeveralDisableAndDeleteIndependently() throws {
        var groups = try store.apply(.save(first), to: [])
        groups = try store.apply(.save(second), to: groups)
        XCTAssertEqual(groups, [first, second])
        XCTAssertEqual(writes, 0)
        groups = try store.apply(.setEnabled(groups[0], true), to: groups)
        groups = try store.apply(.setEnabled(groups[1], true), to: groups)
        XCTAssertEqual(try store.load(), groups)
        XCTAssertTrue(groups.allSatisfy(\.isEnabled))
        let both = try String(contentsOf: hosts, encoding: .utf8)
        XCTAssertTrue(both.contains(first.content))
        XCTAssertTrue(both.contains(second.content))

        groups = try store.apply(.setEnabled(groups[0], false), to: groups)
        XCTAssertEqual(groups[0], first)
        let one = try String(contentsOf: hosts, encoding: .utf8)
        XCTAssertFalse(one.contains(first.content))
        XCTAssertTrue(one.contains(second.content))
        groups = try store.apply(.delete(groups[1]), to: groups)
        XCTAssertEqual(groups, [first])
        XCTAssertEqual(try Data(contentsOf: hosts), original)
        XCTAssertEqual(try store.apply(.delete(first), to: groups), [])
        XCTAssertEqual(try store.load(), [])
        XCTAssertEqual(writes, 4)
    }

    func testEditingActiveGroupAndPreservingOutsideChanges() throws {
        let external = Data("10.0.0.1 outside.test".utf8)
        try external.write(to: hosts)
        var groups = try store.apply(.save(first), to: [])
        groups = try store.apply(.setEnabled(first, true), to: groups)
        var updated = groups[0]
        updated.name = "重命名"
        groups = try store.apply(.save(updated), to: groups)
        XCTAssertEqual(writes, 1)
        let prefix = Data("# 新增手动配置\n".utf8)
        try (prefix + Data(contentsOf: hosts)).write(to: hosts)
        updated.content = "10.1.2.3 api.test"
        groups = try store.apply(.save(updated), to: groups)
        XCTAssertEqual(try store.load(), [updated])
        let file = try String(contentsOf: hosts, encoding: .utf8)
        XCTAssertTrue(file.contains(updated.content))
        XCTAssertFalse(file.contains(first.content))
        _ = try store.apply(.delete(updated), to: groups)
        XCTAssertEqual(try Data(contentsOf: hosts), prefix + external)
    }

    func testRejectedWriteLeavesCatalogAndHostsUntouched() throws {
        let rejecting = HostsStore(catalog: catalog, hosts: hosts) { _, _ in throw CocoaError(.userCancelled) }
        var groups = try store.apply(.save(first), to: [])
        XCTAssertThrowsError(try rejecting.apply(.setEnabled(first, true), to: groups))
        XCTAssertEqual(try store.load(), [first])
        groups = try store.apply(.setEnabled(first, true), to: groups)
        let before = try Data(contentsOf: hosts)
        var edit = groups[0]
        edit.content = "10.0.0.1 changed.test"
        XCTAssertThrowsError(try rejecting.apply(.save(edit), to: groups))
        XCTAssertThrowsError(try rejecting.apply(.delete(groups[0]), to: groups))
        XCTAssertEqual(try store.load(), groups)
        XCTAssertEqual(try Data(contentsOf: hosts), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
    }

    func testEditedOrDuplicateMarkersAreNeverRemoved() throws {
        var groups = try store.apply(.save(first), to: [])
        groups = try store.apply(.setEnabled(first, true), to: groups)
        let file = try String(contentsOf: hosts, encoding: .utf8)
        for damaged in [file + file, file.replacingOccurrences(of: first.content, with: "127.0.0.1 manual.test"),
                        String(file.dropLast(20))] {
            try Data(damaged.utf8).write(to: hosts)
            let refreshed = try store.load()
            XCTAssertNotNil(refreshed[0].conflict)
            XCTAssertThrowsError(try store.apply(.delete(refreshed[0]), to: refreshed))
            XCTAssertEqual(try Data(contentsOf: hosts), Data(damaged.utf8))
        }
        try original.write(to: hosts)
        XCTAssertThrowsError(try store.apply(.delete(groups[0]), to: groups))
        XCTAssertEqual(try store.load(), [first])
    }

    func testValidationAndNormalization() throws {
        let valid = HostsGroup(name: "  样例 ", content: "# 说明\r\n::1\tfoo.test bar\r\n\r\n0.0.0.0 blocked.test.\r\n")
        let group = try valid.validated()
        XCTAssertEqual(group.name, "样例")
        XCTAssertEqual(group.content, "# 说明\n::1\tfoo.test bar\n\n0.0.0.0 blocked.test.")
        for line in ["", "# only", "999.0.0.1 name", "::1", "127.0.0.1 a..b", "127.0.0.1 http://foo",
                     "127.0.0.1 a:80", "127.0.0.1 foo\0bar", "::1 ok\n# InvokeCat END x"] {
            XCTAssertThrowsError(try HostsGroup(name: "a", content: line).validated(), line)
        }
        XCTAssertThrowsError(try HostsGroup(name: " ", content: first.content).validated())
        let groups = try store.apply(.save(first), to: [])
        XCTAssertThrowsError(try store.apply(.save(HostsGroup(name: first.name, content: second.content)), to: groups))
        XCTAssertEqual(writes, 0)
    }
}
