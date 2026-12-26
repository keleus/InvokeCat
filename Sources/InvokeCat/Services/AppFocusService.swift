import AppKit
import Foundation

/// Hammerspoon-style `launchOrFocus` toggle:
/// frontmost -> hide; otherwise launch (if needed) or focus/unhide.
@MainActor
enum AppFocusService {
    static func toggle(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let app = runningApp(bundleID: trimmed) {
            if app.isActive && !app.isHidden {
                app.hide()
            } else {
                focusOrOpen(bundleID: trimmed, runningApp: app)
            }
            return
        }

        focusOrOpen(bundleID: trimmed, runningApp: nil)
    }

    private static func runningApp(bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })
    }

    private static func focusOrOpen(bundleID: String, runningApp: NSRunningApplication?) {
        if runningApp?.isHidden == true {
            runningApp?.unhide()
        }

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                if let error {
                    NSLog("[InvokeCat] Failed to focus/open \(bundleID): \(error.localizedDescription)")
                    app?.activate(options: [.activateAllWindows])
                }
            }
        } else if let app = runningApp {
            app.activate(options: [.activateAllWindows])
        } else {
            NSLog("[InvokeCat] No application found for bundle ID: \(bundleID)")
        }
    }
}
