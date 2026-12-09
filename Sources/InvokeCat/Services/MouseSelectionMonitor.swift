import AppKit
import ApplicationServices
import Foundation
import InvokeCatCore

final class MouseSelectionMonitor {
    static let shared = MouseSelectionMonitor()

    var onTextSelected: ((String, NSPoint, Bool) -> Void)?
    var onMouseDownOutsideApp: (() -> Void)?

    private var globalMonitor: Any?
    private var mouseDownLocation: NSPoint = .zero
    private var isDragging = false
    private var pendingWorkItem: DispatchWorkItem?
    private var longPressWorkItem: DispatchWorkItem?
    private var lastTriggerTime: Date = .distantPast

    private init() {}

    func start() {
        stop()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .otherMouseDown, .otherMouseUp]
        ) { [weak self] event in
            self?.handleGlobalEvent(event)
        }
    }

    func stop() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
    }

    func captureSelectionNow(immediateExpand: Bool) {
        guard AppSettingsStore.shared.data.selectionEnabled else { return }
        guard !isFrontmostExcluded() else { return }
        captureSelectionAndNotify(at: NSEvent.mouseLocation, immediateExpand: immediateExpand)
    }

    private func handleGlobalEvent(_ event: NSEvent) {
        let screenPoint = NSEvent.mouseLocation

        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            if !isPointInsideFloatingHUD(screenPoint) {
                onMouseDownOutsideApp?()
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
            let settings = AppSettingsStore.shared.data
            guard settings.selectionEnabled else { return }
            let mode = settings.resolvedTriggerMode
            guard mode == .hoverIcon || mode == .clickIcon else { return }
            guard !isPointInsideFloatingHUD(screenPoint) else { return }
            guard !isFrontmostExcluded() else { return }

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
            let settings = AppSettingsStore.shared.data
            guard settings.selectionEnabled,
                  settings.resolvedTriggerMode == .mouseButtonLongPress,
                  event.buttonNumber == settings.resolvedSelectionMouseButton.rawValue,
                  !isPointInsideFloatingHUD(screenPoint),
                  !isFrontmostExcluded() else {
                return
            }

            longPressWorkItem?.cancel()
            let delaySec = max(0.12, Double(settings.resolvedSelectionLongPressMs) / 1000.0)
            let work = DispatchWorkItem { [weak self] in
                self?.captureSelectionAndNotify(at: NSEvent.mouseLocation, immediateExpand: true)
            }
            longPressWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delaySec, execute: work)

        case .otherMouseUp:
            if event.buttonNumber == AppSettingsStore.shared.data.resolvedSelectionMouseButton.rawValue {
                longPressWorkItem?.cancel()
                longPressWorkItem = nil
            }

        default:
            break
        }
    }

    private func isPointInsideFloatingHUD(_ point: NSPoint) -> Bool {
        for window in NSApp.windows where window.isVisible && window is FloatingHUDPanel {
            var hitFrame = window.frame
            if let root = window.contentView as? TransparentHitTestContainerView {
                hitFrame = hitFrame.insetBy(dx: root.inset, dy: root.inset)
            }
            if hitFrame.contains(point) {
                return true
            }
        }
        return false
    }

    private func isFrontmostExcluded() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            return false
        }
        if bundleID == Bundle.main.bundleIdentifier {
            return true
        }
        return AppSettingsStore.shared.data.excludedBundleIDs.contains(bundleID)
    }

    private func captureSelectionAndNotify(at screenPoint: NSPoint, immediateExpand: Bool) {
        guard AccessibilityHelper.isTrusted else { return }

        // 1. Primary path: read selected text via Accessibility API (zero clipboard side-effects)
        if let axText = readSelectedTextViaAccessibility(),
           !axText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = axText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count <= 5000 {
                onTextSelected?(trimmed, screenPoint, immediateExpand)
            }
            return
        }

        // 2. Fallback path: temporary Cmd+C with full pasteboard backup & restore (for Electron/Chromium apps)
        guard AppSettingsStore.shared.data.selectionUseCmdCFallback else { return }
        readSelectedTextViaCmdCFallback { [weak self] captured in
            guard let self, let captured else { return }
            let trimmed = captured.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 5000 else { return }
            self.onTextSelected?(trimmed, screenPoint, immediateExpand)
        }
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

        // Direct selected text attribute
        var selectedObj: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            &selectedObj
        )
        if status == .success, let text = selectedObj as? String, !text.isEmpty {
            return text
        }

        // Parameterized fallback using selected range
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
        let pb = NSPasteboard.general
        ClipboardManager.shared.suppressRecording(for: 1.0)

        // Snapshot current pasteboard contents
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

        // Post Cmd+C
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true) // 'C'
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            var captured: String?
            if pb.changeCount != beforeCount {
                captured = pb.string(forType: .string)

                // Restore original pasteboard contents cleanly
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
            ClipboardManager.shared.syncChangeCount()
            completion(captured)
        }
    }
}
