import AppKit
import ApplicationServices
import Foundation
import InvokeCatCore

@MainActor
final class HelperAppDelegate: NSObject, NSApplicationDelegate {
    private var globalMonitor: Any?
    private var heartbeatTimer: Timer?
    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var pendingWorkItem: DispatchWorkItem?
    private var longPressWorkItem: DispatchWorkItem?
    private var lastTriggerTime: Date = .distantPast
    private var settings = AppSettingsData()

    private let center = DistributedNotificationCenter.default()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Ensure single instance of InvokeCatHelper
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: HelperIPC.helperBundleID)
        let myPID = ProcessInfo.processInfo.processIdentifier
        for app in running where app.processIdentifier != myPID {
            app.terminate()
        }

        reloadSettings()
        subscribeToCommands()
        startMouseMonitor()
        publishStatus()

        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.publishStatus()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
        }
        heartbeatTimer?.invalidate()
        center.removeObserver(self)
    }

    private func reloadSettings() {
        let store = AppSettingsStore()
        store.load()
        self.settings = store.data
    }

    private func subscribeToCommands() {
        center.addObserver(
            self,
            selector: #selector(handleMainCommand(_:)),
            name: HelperIPC.NotificationName.mainCommand,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleMainCommand(_ note: Notification) {
        guard let cmd = HelperIPC.decodeJSON(HelperIPC.CommandPayload.self, from: note.object as? String) else {
            return
        }
        switch cmd.action {
        case "ping":
            publishStatus()
        case "reloadConfig":
            reloadSettings()
            publishStatus()
        case "promptAX":
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [key: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            publishStatus()
        case "paste":
            simulatePaste()
        case "captureSelection":
            reloadSettings()
            guard settings.selectionEnabled, !isFrontmostMainApp(), !isFrontmostExcluded() else { return }
            captureSelectionAndNotify(at: NSEvent.mouseLocation, immediateExpand: true)
        case "quit":
            NSApp.terminate(nil)
        default:
            break
        }
    }

    private func publishStatus() {
        let payload = HelperIPC.StatusPayload(
            pid: ProcessInfo.processInfo.processIdentifier,
            version: HelperIPC.helperVersion,
            axTrusted: AXIsProcessTrusted()
        )
        if let json = HelperIPC.encodeJSON(payload) {
            try? json.data(using: .utf8)?.write(to: HelperIPC.statusFileURL, options: .atomic)
            center.postNotificationName(
                HelperIPC.NotificationName.statusUpdate,
                object: json,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    private func startMouseMonitor() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown, .otherMouseUp]
        ) { [weak self] event in
            Task { @MainActor in
                self?.handleGlobalEvent(event)
            }
        }
    }

    private func handleGlobalEvent(_ event: NSEvent) {
        let screenPoint = NSEvent.mouseLocation

        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if !isFrontmostMainApp() {
                center.postNotificationName(
                    HelperIPC.NotificationName.mouseDownOutside,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
            if event.type == .leftMouseDown {
                mouseDownLocation = screenPoint
                isDragging = false
            }

        case .leftMouseDragged:
            let dist = hypot(screenPoint.x - mouseDownLocation.x, screenPoint.y - mouseDownLocation.y)
            if dist >= 8 {
                isDragging = true
            }

        case .leftMouseUp:
            let shouldInspect = isDragging || event.clickCount >= 2
            isDragging = false
            guard shouldInspect else { return }

            reloadSettings()
            guard settings.selectionEnabled else { return }
            let mode = settings.resolvedTriggerMode
            // Only auto-show circular icon in icon modes; mouse-long-press & hotkey trigger on demand
            guard mode == .hoverIcon || mode == .clickIcon else { return }
            guard !isFrontmostMainApp(), !isFrontmostExcluded() else { return }

            let now = Date()
            if now.timeIntervalSince(lastTriggerTime) < 0.15 { return }
            lastTriggerTime = now

            pendingWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.captureSelectionAndNotify(at: screenPoint, immediateExpand: false)
            }
            pendingWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)

        case .otherMouseDown:
            reloadSettings()
            guard settings.selectionEnabled,
                  settings.resolvedTriggerMode == .mouseButtonLongPress,
                  event.buttonNumber == settings.resolvedSelectionMouseButton.rawValue,
                  !isFrontmostMainApp(),
                  !isFrontmostExcluded() else {
                return
            }

            longPressWorkItem?.cancel()
            let delaySec = max(0.12, Double(settings.resolvedSelectionLongPressMs) / 1000.0)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.captureSelectionAndNotify(at: NSEvent.mouseLocation, immediateExpand: true)
            }
            longPressWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delaySec, execute: work)

        case .otherMouseUp:
            if event.buttonNumber == settings.resolvedSelectionMouseButton.rawValue {
                longPressWorkItem?.cancel()
                longPressWorkItem = nil
            }

        default:
            break
        }
    }

    private func isFrontmostMainApp() -> Bool {
        let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return bid == "com.invokecat.app" || bid == HelperIPC.helperBundleID
    }

    private func isFrontmostExcluded() -> Bool {
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return false
        }
        return settings.excludedBundleIDs.contains(bundleID)
    }

    private func captureSelectionAndNotify(at screenPoint: NSPoint, immediateExpand: Bool) {
        guard AXIsProcessTrusted() else { return }

        if let axText = readSelectedTextViaAccessibility() {
            let trimmed = axText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && trimmed.count <= 5000 {
                sendTextSelected(trimmed, at: screenPoint, immediateExpand: immediateExpand)
                return
            }
        }

        guard settings.selectionUseCmdCFallback else { return }
        readSelectedTextViaCmdCFallback { [weak self] captured in
            guard let self, let captured else { return }
            let trimmed = captured.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 5000 else { return }
            self.sendTextSelected(trimmed, at: screenPoint, immediateExpand: immediateExpand)
        }
    }

    private func sendTextSelected(_ text: String, at point: NSPoint, immediateExpand: Bool) {
        let payload = HelperIPC.SelectionPayload(text: text, x: point.x, y: point.y, immediateExpand: immediateExpand)
        guard let json = HelperIPC.encodeJSON(payload) else { return }
        center.postNotificationName(
            HelperIPC.NotificationName.textSelected,
            object: json,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func readSelectedTextViaAccessibility() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedObj
        )
        guard focusStatus == .success, let focusedElement = focusedObj else {
            return nil
        }

        let element = focusedElement as! AXUIElement

        var selectedObj: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            &selectedObj
        )
        if status == .success, let text = selectedObj as? String, !text.isEmpty {
            return text
        }

        var rangeObj: CFTypeRef?
        let rangeStatus = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeObj
        )
        if rangeStatus == .success, let rangeVal = rangeObj {
            var strObj: CFTypeRef?
            let paramStatus = AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXStringForRangeParameterizedAttribute as CFString,
                rangeVal,
                &strObj
            )
            if paramStatus == .success, let text = strObj as? String, !text.isEmpty {
                return text
            }
        }

        return nil
    }

    private func readSelectedTextViaCmdCFallback(completion: @escaping (String?) -> Void) {
        // Tell main app to suppress clipboard recording before simulating Cmd+C
        center.postNotificationName(
            HelperIPC.NotificationName.suppressClipboard,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )

        let pb = NSPasteboard.general
        let backup: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }

        let beforeCount = pb.changeCount

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
            keyDown?.flags = .maskCommand
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
            keyUp?.flags = .maskCommand
            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                var captured: String?
                if pb.changeCount != beforeCount {
                    captured = pb.string(forType: .string)

                    pb.clearContents()
                    if !backup.isEmpty {
                        let restoredItems: [NSPasteboardItem] = backup.map { dict in
                            let item = NSPasteboardItem()
                            for (type, data) in dict {
                                item.setData(data, forType: type)
                            }
                            return item
                        }
                        pb.writeObjects(restoredItems)
                    }
                }
                completion(captured)
            }
        }
    }

    private func simulatePaste() {
        guard AXIsProcessTrusted() else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            keyUp?.post(tap: .cghidEventTap)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = HelperAppDelegate()
    app.delegate = delegate
    app.run()
}
