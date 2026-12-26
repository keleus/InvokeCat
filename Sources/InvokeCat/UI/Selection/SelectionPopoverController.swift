import AppKit
import InvokeCatCore
import SwiftUI

final class FloatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let text = firstResponder as? NSText {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased()
            if flags == .command {
                switch chars {
                case "a":
                    text.selectAll(self)
                    return true
                case "c":
                    text.copy(self)
                    return true
                case "v":
                    text.paste(self)
                    return true
                case "x":
                    text.cut(self)
                    return true
                case "z":
                    if NSApp.sendAction(Selector(("undo:")), to: nil, from: self) {
                        return true
                    }
                    if let undoManager = firstResponder?.undoManager, undoManager.canUndo {
                        undoManager.undo()
                        return true
                    }
                default:
                    break
                }
            } else if flags == [.command, .shift], chars == "z" {
                if NSApp.sendAction(Selector(("redo:")), to: nil, from: self) {
                    return true
                }
                if let undoManager = firstResponder?.undoManager, undoManager.canRedo {
                    undoManager.redo()
                    return true
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class SelectionPopoverController: NSObject, NSWindowDelegate {
    static let shared = SelectionPopoverController()

    private let viewModel = SelectionActionViewModel()
    private var panel: FloatingHUDPanel?
    private var localKeyMonitor: Any?
    private var resizeWorkItem: DispatchWorkItem?
    private var autoHideWorkItem: DispatchWorkItem?
    private var isShowingCircle = false
    private var lastAnchorPoint: NSPoint = .zero
    private var currentPopoverWidth: CGFloat = 480
    private var currentPopoverMaxHeight: CGFloat = 560
    private var previousApp: NSRunningApplication?
    var onOpenSettings: (() -> Void)?

    private override init() {
        super.init()
        viewModel.onContentHeightMayHaveChanged = { [weak self] in
            self?.resizePanelForCurrentContent()
        }
    }

    func handleTextSelected(_ text: String, at screenPoint: NSPoint, immediateExpand: Bool = false) {
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = (front?.bundleIdentifier != Bundle.main.bundleIdentifier) ? front : nil

        let hasSmartMatch = viewModel.analyze(for: text)
        let settings = AppSettingsStore.shared.data
        lastAnchorPoint = screenPoint

        if immediateExpand {
            if hasSmartMatch {
                viewModel.activatePendingRequests()
            }
            showExpandedPopover(near: screenPoint)
            return
        }

        guard hasSmartMatch || settings.resolvedSelectionAllowSameLanguage else {
            dismiss(restoreFocus: false)
            return
        }

        showCircularButton(near: screenPoint)
    }

    func dismiss(restoreFocus: Bool = true) {
        let shouldRestore = restoreFocus
            && panel != nil
            && !isShowingCircle
            && !LauncherWindowController.shared.isVisible

        resizeWorkItem?.cancel()
        resizeWorkItem = nil
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        removeKeyMonitor()
        viewModel.cancelAll()
        if let existing = panel {
            existing.delegate = nil
            existing.contentView = nil
            existing.orderOut(nil)
        }
        panel = nil
        isShowingCircle = false

        if shouldRestore, let targetApp = previousApp, !targetApp.isTerminated {
            if NSApp.isActive {
                NSApp.yieldActivation(to: targetApp)
            }
            if !targetApp.isActive {
                targetApp.activate()
            }
        }
        previousApp = nil
    }

    private func showCircularButton(near point: NSPoint) {
        resizeWorkItem?.cancel()
        resizeWorkItem = nil
        autoHideWorkItem?.cancel()
        removeKeyMonitor()
        panel?.delegate = nil
        panel?.contentView = nil
        panel?.orderOut(nil)
        isShowingCircle = true

        let circleView = SelectionCircleButtonView(
            hasDecode: viewModel.hasAutoDecode,
            isForeignLanguage: viewModel.isForeignLanguage,
            hoverToTrigger: AppSettingsStore.shared.data.resolvedHoverToTrigger,
            onTrigger: { [weak self] in
                guard let self, self.isShowingCircle else { return }
                self.viewModel.activatePendingRequests()
                self.showExpandedPopover(near: self.lastAnchorPoint)
            }
        )

        let size = NSSize(width: 30, height: 30)
        let p = makePanel(size: size, nonActivating: true)
        NativeHUDChrome.mount(
            rootView: circleView,
            in: p,
            contentSize: size,
            cornerRadius: 15,
            shadowInset: NativeHUDChrome.compactShadowInset,
            shadowRadius: 6,
            shadowYOffset: 3,
            forceCleanCircle: true
        )
        positionCircle(p, near: point)
        p.orderFrontRegardless()
        self.panel = p

        // Auto-hide the circular button if ignored for 6 seconds
        let hideWork = DispatchWorkItem { [weak self] in
            guard let self, self.isShowingCircle else { return }
            self.dismiss(restoreFocus: false)
        }
        autoHideWorkItem = hideWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: hideWork)
    }

    private func showExpandedPopover(near point: NSPoint) {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        resizeWorkItem?.cancel()
        resizeWorkItem = nil
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        removeKeyMonitor()
        panel?.delegate = nil
        panel?.contentView = nil
        panel?.orderOut(nil)
        isShowingCircle = false

        let screen = AdaptiveWindowMetrics.activeScreen(near: point)
        let popWidth = AdaptiveWindowMetrics.selectionPopoverWidth(for: screen)
        let popMaxHeight = AdaptiveWindowMetrics.selectionPopoverMaxHeight(for: screen)
        currentPopoverWidth = popWidth
        currentPopoverMaxHeight = popMaxHeight

        let rootView = SelectionPopoverView(
            viewModel: viewModel,
            width: popWidth,
            scrollMaxHeight: max(320, popMaxHeight - 76),
            onDismiss: { [weak self] in self?.dismiss(restoreFocus: true) },
            onOpenSettings: { [weak self] in
                self?.dismiss(restoreFocus: false)
                self?.onOpenSettings?()
            }
        )

        let initialHeight: CGFloat = viewModel.translationTriggered || viewModel.isInSubmenu ? 240 : 230
        let contentSize = NSSize(width: popWidth, height: initialHeight)
        let p = makePanel(size: contentSize, nonActivating: true)
        p.delegate = self
        NativeHUDChrome.mount(
            rootView: rootView,
            in: p,
            contentSize: contentSize,
            cornerRadius: 20,
            shadowInset: NativeHUDChrome.standardShadowInset,
            shadowRadius: 16,
            shadowYOffset: 6
        )

        positionPopover(p, near: point, verticalOffset: 10)
        self.panel = p
        resizePanelForCurrentContent(delay: 0)
        p.orderFrontRegardless()
        p.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let resignedWindow = notification.object as? NSWindow,
              resignedWindow === panel,
              !isShowingCircle else {
            return
        }
        dismiss(restoreFocus: false)
    }

    private func makePanel(size: NSSize, nonActivating: Bool) -> FloatingHUDPanel {
        var style: NSWindow.StyleMask = [.borderless]
        if nonActivating {
            style.insert(.nonactivatingPanel)
        }
        let panel = FloatingHUDPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        return panel
    }

    private func positionCircle(_ panel: NSPanel, near cursor: NSPoint) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let inset = NativeHUDChrome.compactShadowInset
        let visualW = panel.frame.width - inset * 2
        let visualH = panel.frame.height - inset * 2

        var vx = cursor.x + 10
        var vy = cursor.y - visualH - 10
        if vy < visible.minY + 10 { vy = cursor.y + 12 }
        if vx + visualW > visible.maxX - 10 { vx = cursor.x - visualW - 10 }
        panel.setFrameOrigin(NSPoint(x: vx - inset, y: vy - inset))
    }

    private func positionPopover(_ panel: NSPanel, near cursor: NSPoint, verticalOffset: CGFloat) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let inset = NativeHUDChrome.standardShadowInset
        let visualW = panel.frame.width - inset * 2
        let visualH = panel.frame.height - inset * 2

        var vx = cursor.x - visualW * 0.28
        var vy = cursor.y - visualH - verticalOffset

        if vy < visibleFrame.minY + 12 {
            vy = cursor.y + verticalOffset + 10
        }

        vx = max(visibleFrame.minX + 12, min(vx, visibleFrame.maxX - visualW - 12))
        vy = max(visibleFrame.minY + 12, min(vy, visibleFrame.maxY - visualH - 12))

        panel.setFrameOrigin(NSPoint(x: vx - inset, y: vy - inset))
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible, !self.isShowingCircle else {
                return event
            }
            switch event.keyCode {
            case 126: // Up Arrow
                self.viewModel.moveSelection(delta: -1)
                return nil

            case 125: // Down Arrow
                self.viewModel.moveSelection(delta: 1)
                return nil

            case 48: // Tab -> switch to next enabled translation channel
                if !self.viewModel.isInSubmenu && self.viewModel.translationTriggered {
                    self.viewModel.cycleChannel()
                    return nil
                }
                return event

            case 124: // Right Arrow -> Secondary menu / chain (falls back to source transforms)
                if self.viewModel.enterSubmenuForSelectedRow() {
                    self.resizePanelForCurrentContent()
                } else if !self.viewModel.isInSubmenu && self.viewModel.openTransformsForSource() {
                    self.resizePanelForCurrentContent()
                }
                return nil

            case 123: // Left Arrow -> Back from secondary menu or return to action menu
                if self.viewModel.popSubmenu() {
                    self.resizePanelForCurrentContent()
                } else if self.viewModel.returnToActionMenu() {
                    self.resizePanelForCurrentContent()
                }
                return nil

            case 36, 76: // Return / Enter
                let rows = self.viewModel.rows
                let idx = self.viewModel.currentSelectedIndex
                guard rows.indices.contains(idx) else { return nil }
                let row = rows[idx]

                if row.id == .actionAISummary {
                    self.viewModel.triggerAISummary()
                    self.resizePanelForCurrentContent()
                    return nil
                }

                if row.id == .actionManualTranslate {
                    self.viewModel.triggerManualTranslation()
                    self.resizePanelForCurrentContent()
                    return nil
                }

                if row.opensSubmenu {
                    if self.viewModel.enterSubmenu(for: row) {
                        self.resizePanelForCurrentContent()
                    }
                    return nil
                }

                if self.viewModel.copyRow(row) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                        self.dismiss()
                    }
                }
                return nil

            case 53: // Escape
                if self.viewModel.popSubmenu() {
                    self.resizePanelForCurrentContent()
                } else if self.viewModel.canReturnToActionMenu {
                    self.viewModel.returnToActionMenu()
                    self.resizePanelForCurrentContent()
                } else {
                    self.dismiss()
                }
                return nil

            default:
                return event
            }
        }
    }

    private func resizePanelForCurrentContent(delay: TimeInterval = 1.0 / 30) {
        guard let p = panel, !isShowingCircle, resizeWorkItem == nil else { return }
        // Coalesce streaming chunks without postponing the next layout on every token.
        let work = DispatchWorkItem { [weak self, weak p] in
            guard let self else { return }
            self.resizeWorkItem = nil
            guard let p, self.panel === p, !self.isShowingCircle,
                  let fit = NativeHUDChrome.fittingContentSize(in: p) else { return }
            let minimum: CGFloat = self.viewModel.isInSubmenu ? 240 : 160
            let height = min(self.currentPopoverMaxHeight, max(minimum, ceil(fit.height)))
            let currentHeight = p.frame.height - 2 * NativeHUDChrome.standardShadowInset
            guard abs(currentHeight - height) >= 0.5 else { return }
            NativeHUDChrome.updateContentSize(NSSize(width: self.currentPopoverWidth, height: height), in: p)
            self.positionPopover(p, near: self.lastAnchorPoint, verticalOffset: 10)
        }
        resizeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func removeKeyMonitor() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
