import AppKit
import SwiftUI

@MainActor
final class SettingsWindowState: ObservableObject {
    @Published var selectedTab: SettingsTab = .general
}

private struct SettingsContainerView: View {
    @ObservedObject var state: SettingsWindowState
    let onHotKeysChanged: () -> Void

    var body: some View {
        SettingsView(selectedTab: $state.selectedTab, onHotKeysChanged: onHotKeysChanged)
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private let state = SettingsWindowState()
    private var window: NSWindow?
    var onHotKeysChanged: (() -> Void)?

    private override init() {
        super.init()
    }

    func show(tab: SettingsTab = .general) {
        state.selectedTab = tab

        // Show Dock icon while Settings window is open for convenient switching
        NSApp.setActivationPolicy(.regular)

        if let window {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsContainerView(state: state, onHotKeysChanged: { [weak self] in
            self?.onHotKeysChanged?()
        })

        let initialSize = AdaptiveWindowMetrics.settingsInitialSize()
        let w = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        w.minSize = NSSize(width: 680, height: 520)
        w.title = ""
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.backgroundColor = .clear
        w.delegate = self
        w.contentView = NSHostingView(rootView: view)
        w.center()
        w.isReleasedWhenClosed = false
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        self.window = w
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    var hasOpenWindow: Bool {
        guard let window else { return false }
        return window.isVisible || window.isMiniaturized
    }

    @discardableResult
    func deminiaturizeIfNeeded() -> Bool {
        guard let window, window.isMiniaturized else { return false }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let closedWindow = window {
            closedWindow.delegate = nil
            closedWindow.contentView = nil
        }
        window = nil

        // Hide Dock icon again once Settings & Onboarding are both closed
        DispatchQueue.main.async {
            if !self.hasOpenWindow && !OnboardingWindowController.shared.hasOpenWindow {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
