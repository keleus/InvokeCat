import AppKit
import Combine
import Foundation
import InvokeCatCore

@MainActor
final class HelperManager: ObservableObject {
    static let shared = HelperManager()

    @Published private(set) var isInstalled: Bool = false
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var isHelperAXTrusted: Bool = false
    @Published private(set) var helperVersion: String?
    @Published var lastError: String?

    var onTextSelected: ((String, NSPoint, Bool) -> Void)?
    var onMouseDownOutside: (() -> Void)?

    private let center = DistributedNotificationCenter.default()
    private var pollTimer: Timer?
    private var settingsCancellable: AnyCancellable?

    private init() {
        subscribeToHelperEvents()
        refreshState()

        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshState()
            }
        }

        settingsCancellable = AppSettingsStore.shared.$data
            .dropFirst()
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.sendCommand("reloadConfig")
            }
    }

    var bundledHelperURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("InvokeCatHelper.app", isDirectory: true)
    }

    var installedHelperURL: URL {
        HelperIPC.installedHelperURL
    }

    /// True if either the external Helper has Accessibility permission (preferred) OR main app has it locally.
    var isEffectiveAccessibilityReady: Bool {
        (isRunning && isHelperAXTrusted) || AccessibilityHelper.isTrusted
    }

    var needsHelperUpdate: Bool {
        isInstalled && isRunning && helperVersion != HelperIPC.helperVersion
    }

    func refreshState() {
        let fm = FileManager.default
        isInstalled = fm.fileExists(atPath: installedHelperURL.path)

        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: HelperIPC.helperBundleID)
        isRunning = !runningApps.isEmpty

        if isRunning {
            // Read latest status file if available
            if let data = try? Data(contentsOf: HelperIPC.statusFileURL),
               let status = try? JSONDecoder().decode(HelperIPC.StatusPayload.self, from: data),
               runningApps.contains(where: { $0.processIdentifier == status.pid }) {
                isHelperAXTrusted = status.axTrusted
                helperVersion = status.version
            }
            sendCommand("ping")
        } else {
            isHelperAXTrusted = false
        }
    }

    /// Launches the already-installed external Helper without touching its binary (preserves TCC permissions).
    func ensureRunningIfInstalled() {
        refreshState()
        guard isInstalled else { return }
        if !isRunning {
            launchInstalledHelper()
        }
    }

    /// Installs `InvokeCatHelper.app` into `~/Library/Application Support/InvokeCat/` and starts it.
    /// When `forceReinstall == false` and Helper already exists, it preserves the existing binary to keep Accessibility permission intact.
    func installAndStartHelper(forceReinstall: Bool = false) {
        lastError = nil
        let fm = FileManager.default
        let dest = installedHelperURL

        if forceReinstall || !fm.fileExists(atPath: dest.path) {
            guard let source = bundledHelperURL, fm.fileExists(atPath: source.path) else {
                lastError = "未在应用包内找到 InvokeCatHelper.app"
                return
            }

            // Terminate running helper before replacing
            if forceReinstall {
                terminateHelper()
            }

            do {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) {
                    try fm.removeItem(at: dest)
                }
                try fm.copyItem(at: source, to: dest)
            } catch {
                lastError = "安装 Helper 失败：\(error.localizedDescription)"
                return
            }
        }

        launchInstalledHelper()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshState()
        }
    }

    func launchInstalledHelper() {
        let url = installedHelperURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.lastError = "启动 Helper 失败：\(error.localizedDescription)"
                } else {
                    self?.refreshState()
                }
            }
        }
    }

    func terminateHelper() {
        sendCommand("quit")
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: HelperIPC.helperBundleID) {
            app.terminate()
        }
    }

    func requestHelperAccessibilityPrompt() {
        if !isInstalled {
            installAndStartHelper(forceReinstall: false)
        } else if !isRunning {
            launchInstalledHelper()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.sendCommand("promptAX")
            AccessibilityHelper.openAccessibilitySettings()
        }
    }

    func revealHelperInFinder() {
        guard FileManager.default.fileExists(atPath: installedHelperURL.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([installedHelperURL])
    }

    func requestPaste() {
        if isRunning && isHelperAXTrusted {
            sendCommand("paste")
        } else if AccessibilityHelper.isTrusted {
            ClipboardManager.shared.simulateLocalPaste()
        }
    }

    func requestCaptureSelection() {
        if isRunning && isHelperAXTrusted {
            sendCommand("captureSelection")
        } else {
            MouseSelectionMonitor.shared.captureSelectionNow(immediateExpand: true)
        }
    }

    private func sendCommand(_ action: String) {
        guard let json = HelperIPC.encodeJSON(HelperIPC.CommandPayload(action: action)) else { return }
        center.postNotificationName(
            HelperIPC.NotificationName.mainCommand,
            object: json,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func subscribeToHelperEvents() {
        center.addObserver(
            self,
            selector: #selector(handleTextSelected(_:)),
            name: HelperIPC.NotificationName.textSelected,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self,
            selector: #selector(handleMouseDownOutside(_:)),
            name: HelperIPC.NotificationName.mouseDownOutside,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self,
            selector: #selector(handleSuppressClipboard(_:)),
            name: HelperIPC.NotificationName.suppressClipboard,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self,
            selector: #selector(handleStatusUpdate(_:)),
            name: HelperIPC.NotificationName.statusUpdate,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleTextSelected(_ note: Notification) {
        guard let payload = HelperIPC.decodeJSON(HelperIPC.SelectionPayload.self, from: note.object as? String) else {
            return
        }
        onTextSelected?(payload.text, NSPoint(x: payload.x, y: payload.y), payload.immediateExpand ?? false)
    }

    @objc private func handleMouseDownOutside(_ note: Notification) {
        onMouseDownOutside?()
    }

    @objc private func handleSuppressClipboard(_ note: Notification) {
        ClipboardManager.shared.suppressRecording(for: 1.0)
    }

    @objc private func handleStatusUpdate(_ note: Notification) {
        guard let status = HelperIPC.decodeJSON(HelperIPC.StatusPayload.self, from: note.object as? String) else {
            return
        }
        isRunning = true
        isHelperAXTrusted = status.axTrusted
        helperVersion = status.version
    }
}
