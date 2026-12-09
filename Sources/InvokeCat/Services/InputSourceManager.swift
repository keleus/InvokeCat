import AppKit
import Carbon
import Foundation
import InvokeCatCore

struct InputSourceInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let ref: TISInputSource

    static func == (lhs: InputSourceInfo, rhs: InputSourceInfo) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name
    }
}

enum InputSources {
    /// All enabled, selectable keyboard input sources (layouts and input method modes).
    static func all() -> [InputSourceInfo] {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?
            .takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return list.compactMap { src in
            // The parent of a mode-enabled input method duplicates its modes; skip it.
            if string(src, kTISPropertyInputSourceType) == kTISTypeKeyboardInputMethodModeEnabled as String {
                return nil
            }
            guard let id = string(src, kTISPropertyInputSourceID),
                  let name = string(src, kTISPropertyLocalizedName) else {
                return nil
            }
            return InputSourceInfo(id: id, name: name, ref: src)
        }
    }

    static var currentID: String? {
        string(TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID)
    }

    @discardableResult
    static func select(id: String) -> Bool {
        if currentID == id { return true }
        guard let src = all().first(where: { $0.id == id }) else { return false }
        return TISSelectInputSource(src.ref) == noErr
    }

    private static func string(_ src: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(src, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue() as? String
    }
}

@MainActor
final class InputSourceManager: ObservableObject {
    static let shared = InputSourceManager()

    @Published private(set) var lastActiveBundleID: String?
    @Published private(set) var availableSources: [InputSourceInfo] = []

    private var workspaceObserver: NSObjectProtocol?

    private init() {
        refreshAvailableSources()
    }

    func start() {
        stop()
        refreshAvailableSources()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor in
                self?.handleActivatedApp(app)
            }
        }

        if let front = NSWorkspace.shared.frontmostApplication {
            handleActivatedApp(front)
        }
    }

    func stop() {
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }
    }

    func refreshAvailableSources() {
        availableSources = InputSources.all()
    }

    func handleActivatedApp(_ app: NSRunningApplication) {
        guard let bundleID = app.bundleIdentifier,
              bundleID != Bundle.main.bundleIdentifier else {
            return
        }
        lastActiveBundleID = bundleID
        applyIfEnabled(for: bundleID)
    }

    func applyIfEnabled(for bundleID: String) {
        let settings = AppSettingsStore.shared.data
        guard settings.resolvedInputSourceSwitchingEnabled else { return }
        guard let target = settings.targetInputSourceID(for: bundleID) else { return }

        InputSources.select(id: target)
        // The system (or the app) may restore its own input source right after activation; re-assert once.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard self?.lastActiveBundleID == bundleID else { return }
            guard AppSettingsStore.shared.data.resolvedInputSourceSwitchingEnabled else { return }
            InputSources.select(id: target)
        }
    }

    func setRule(bundleID: String, sourceID: String?, applyIfCurrent: Bool = true) {
        AppSettingsStore.shared.data.setInputSourceRule(bundleID: bundleID, sourceID: sourceID)
        if applyIfCurrent && lastActiveBundleID == bundleID {
            applyIfEnabled(for: bundleID)
        }
    }

    func setDefaultSource(_ sourceID: String?) {
        AppSettingsStore.shared.data.defaultInputSourceID = sourceID
        if let current = lastActiveBundleID,
           AppSettingsStore.shared.data.resolvedInputSourceRules[current] == nil {
            applyIfEnabled(for: current)
        }
    }

    func sourceName(for sourceID: String) -> String {
        if let cached = availableSources.first(where: { $0.id == sourceID }) {
            return cached.name
        }
        let fresh = InputSources.all()
        return fresh.first(where: { $0.id == sourceID })?.name ?? sourceID
    }

    static func appName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    static func appIcon(for bundleID: String, size: CGFloat = 16) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: size, height: size)
        return icon
    }
}
