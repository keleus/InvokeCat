import AppKit
import InvokeCatCore
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private var window: NSWindow?

    private override init() {
        super.init()
    }

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    var hasOpenWindow: Bool {
        window != nil
    }

    func show() {
        // Show Dock icon while Onboarding window is open, matching Settings window behavior
        NSApp.setActivationPolicy(.regular)

        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = OnboardingView { [weak self] in
            self?.close()
        }

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 504, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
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

    func close() {
        guard let window else {
            restoreActivationPolicyIfNeeded()
            return
        }
        self.window = nil
        window.delegate = nil
        window.orderOut(nil)
        window.close()
        restoreActivationPolicyIfNeeded()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        if AccessibilityHelper.isTrusted {
            AppSettingsStore.shared.data.hasCompletedOnboarding = true
        }
        DispatchQueue.main.async {
            self.restoreActivationPolicyIfNeeded()
        }
    }

    private func restoreActivationPolicyIfNeeded() {
        if !isVisible && !SettingsWindowController.shared.isVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
