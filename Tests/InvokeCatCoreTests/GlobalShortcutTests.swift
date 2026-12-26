import XCTest
@testable import InvokeCatCore

final class GlobalShortcutTests: XCTestCase {
    private let app = GlobalShortcut(id: .application("test.editor"), title: "Editor")
    private let custom = HotKeyCombo(keyCode: 19, modifiers: HotKeyCombo.defaultLauncher.modifiers)

    func testLegacyDefaultsAndInactiveSelection() throws {
        var data = AppSettingsData()
        data.selectionHotKey = nil
        data.selectionTriggerMode = .hoverIcon
        let rows = data.configuredShortcuts
        XCTAssertEqual(rows.map(\.id), [.launcher, .clipboard, .selection, .application(AppFocusHotKeyRule.defaultRex.bundleID)])
        XCTAssertEqual(rows[2].combo, .defaultSelection)
        XCTAssertThrowsError(try data.setShortcut(app, combo: .defaultSelection))
        try data.setShortcut(rows[2], combo: custom)
        XCTAssertEqual(data.resolvedSelectionHotKey, custom)
        XCTAssertEqual(data.resolvedTriggerMode, .hoverIcon)
        try data.setShortcut(rows[2], combo: nil)
        XCTAssertEqual(data.resolvedSelectionHotKey, .defaultSelection)
    }

    func testConflictsInEitherDirectionPreserveBindings() throws {
        var data = AppSettingsData()
        let original = data
        let rows = data.configuredShortcuts
        for (target, owner) in [(app, rows[0]), (rows[3], rows[1]), (rows[0], rows[3]), (rows[1], rows[0])] {
            XCTAssertThrowsError(try data.setShortcut(target, combo: owner.combo)) { error in
                XCTAssertEqual(error as? GlobalShortcut.AssignmentError, .conflict(owner.title))
            }
            XCTAssertEqual(data, original)
        }
        try data.setShortcut(rows[0], combo: custom)
        try data.setShortcut(app, combo: .defaultLauncher)
        XCTAssertThrowsError(try data.setShortcut(rows[0], combo: nil))
        XCTAssertEqual(data.launcherHotKey, custom)
    }

    func testAppEditAndRemovalRoundTrip() throws {
        var data = AppSettingsData()
        let rex = try XCTUnwrap(data.configuredShortcuts.last)
        try data.setShortcut(rex, combo: nil)
        XCTAssertTrue(data.resolvedAppFocusRules.isEmpty)
        try data.setShortcut(app, combo: custom)
        let id = try XCTUnwrap(data.resolvedAppFocusRules.first?.id)
        try data.setShortcut(app, combo: AppFocusHotKeyRule.defaultRex.hotKey)
        XCTAssertEqual(data.resolvedAppFocusRules.map(\.id), [id])
        XCTAssertEqual(data.resolvedAppFocusRules.first?.hotKey, AppFocusHotKeyRule.defaultRex.hotKey)
        try data.setShortcut(app, combo: nil)
        let saved = try JSONEncoder().encode(data)
        XCTAssertTrue(try JSONDecoder().decode(AppSettingsData.self, from: saved).resolvedAppFocusRules.isEmpty)
    }

    func testRegistrationLimitAllowsEditingExistingApps() throws {
        var data = AppSettingsData()
        data.appFocusRules = (0..<AppSettingsData.appFocusLimit).map {
            AppFocusHotKeyRule(bundleID: "app.\($0)", appName: "App \($0)",
                               hotKey: HotKeyCombo(keyCode: UInt32($0), modifiers: 0x1900))
        }
        XCTAssertThrowsError(try data.setShortcut(app, combo: custom)) { error in
            XCTAssertEqual(error as? GlobalShortcut.AssignmentError, .applicationLimit)
        }
        let last = try XCTUnwrap(data.configuredShortcuts.last)
        try data.setShortcut(last, combo: custom)
        XCTAssertEqual(data.resolvedAppFocusRules.last?.hotKey, custom)
    }
}
