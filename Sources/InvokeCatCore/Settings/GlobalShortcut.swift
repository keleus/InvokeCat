import Foundation

/// A row in the shortcut list. Apps without a binding are never persisted.
public struct GlobalShortcut: Identifiable, Equatable, Sendable {
    public enum Action: Hashable, Sendable {
        case launcher
        case clipboard
        case selection
        case application(String)
    }

    public let id: Action
    public let title: String
    public let combo: HotKeyCombo?

    public init(id: Action, title: String, combo: HotKeyCombo? = nil) {
        self.id = id
        self.title = title
        self.combo = combo
    }

    public var defaultCombo: HotKeyCombo? {
        switch id {
        case .launcher: return .defaultLauncher
        case .clipboard: return .defaultClipboard
        case .selection: return .defaultSelection
        case .application: return nil
        }
    }

    public enum AssignmentError: Error, Equatable {
        case conflict(String)
        case applicationLimit
    }
}

extension AppSettingsData {
    public static let appFocusLimit = 50

    public var configuredShortcuts: [GlobalShortcut] {
        [
            GlobalShortcut(id: .launcher, title: "呼出主启动器", combo: launcherHotKey),
            GlobalShortcut(id: .clipboard, title: "打开剪切板历史", combo: clipboardHotKey),
            GlobalShortcut(id: .selection, title: "呼出划词浮窗", combo: resolvedSelectionHotKey)
        ] + resolvedAppFocusRules.map {
            GlobalShortcut(id: .application($0.bundleID),
                           title: $0.appName.isEmpty ? $0.bundleID : $0.appName,
                           combo: $0.hotKey)
        }
    }

    /// Passing nil restores a built-in default or removes an application binding.
    public mutating func setShortcut(_ shortcut: GlobalShortcut, combo: HotKeyCombo?) throws(GlobalShortcut.AssignmentError) {
        guard let combo = combo ?? shortcut.defaultCombo else {
            if case .application(let bundleID) = shortcut.id {
                appFocusRules = resolvedAppFocusRules.filter { $0.bundleID != bundleID }
            }
            return
        }
        // Keep the selection shortcut reserved even when a mouse trigger is active.
        if let owner = configuredShortcuts.first(where: { $0.id != shortcut.id && $0.combo == combo }) {
            throw GlobalShortcut.AssignmentError.conflict(owner.title)
        }
        switch shortcut.id {
        case .launcher: launcherHotKey = combo
        case .clipboard: clipboardHotKey = combo
        case .selection: selectionHotKey = combo
        case .application(let bundleID):
            var rules = resolvedAppFocusRules
            if let index = rules.firstIndex(where: { $0.bundleID == bundleID }) {
                rules[index].hotKey = combo
            } else {
                guard rules.count < Self.appFocusLimit else {
                    throw GlobalShortcut.AssignmentError.applicationLimit
                }
                rules.append(AppFocusHotKeyRule(bundleID: bundleID, appName: shortcut.title, hotKey: combo))
            }
            appFocusRules = rules
        }
    }
}
