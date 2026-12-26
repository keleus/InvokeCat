import XCTest
@testable import InvokeCatCore

final class ShortcutCatalogTests: XCTestCase {
    func testGroupingSearchAndDeduplication() {
        var data = AppSettingsData()
        data.appFocusRules = [
            AppFocusHotKeyRule(bundleID: "org.a", appName: "旧名称", hotKey: .defaultLauncher),
            AppFocusHotKeyRule(bundleID: "org.missing", appName: "已卸载", hotKey: .defaultClipboard)
        ]
        let apps: [ShortcutCatalog.Application] = [
            .init(bundleID: "org.a", title: "新名称", aliases: ["Editor"]),
            .init(bundleID: "org.b", title: "微信", aliases: ["WeChat", "wx", "weixin"]),
            .init(bundleID: "org.b", title: "第二份", aliases: []),
            .init(bundleID: "", title: "无效", aliases: [])
        ]
        let catalog = ShortcutCatalog(configured: data.configuredShortcuts, applications: apps)
        let groups = catalog.sections(matching: "")
        XCTAssertEqual(groups.map(\.id), [.system, .assigned, .available])
        XCTAssertEqual(groups.map { $0.shortcuts.count }, [3, 2, 1])
        XCTAssertEqual(catalog.conflicts, [.defaultLauncher, .defaultClipboard])
        for term in ["WX", "微信", "wechat", " weixin ", "org.b"] {
            XCTAssertEqual(catalog.sections(matching: term).flatMap(\.shortcuts).map(\.id), [.application("org.b")])
        }
        for term in ["未命中", "第二份"] {
            XCTAssertTrue(catalog.sections(matching: term).isEmpty)
        }
        for term in ["新名称", "editor", "旧名称", "org.missing"] {
            XCTAssertEqual(catalog.sections(matching: term).map(\.id), [.assigned])
        }
        XCTAssertEqual(catalog.sections(matching: "剪贴板").flatMap(\.shortcuts).map(\.id), [.clipboard])
        XCTAssertEqual(catalog.sections(matching: "⌥Space").map(\.id), [.system, .assigned])
    }

    func testExtendedKeyLabels() {
        for (code, label) in [(123, "←"), (126, "↑"), (43, ","), (42, "\\"), (117, "⌦"),
                              (105, "F13"), (90, "F20"), (82, "Num 0"), (91, "Num 8")] {
            XCTAssertEqual(HotKeyCombo.keyName(for: UInt32(code)), label)
        }
    }
}
