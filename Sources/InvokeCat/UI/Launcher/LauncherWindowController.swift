import AppKit
import InvokeCatCore
import SwiftUI

@MainActor
final class LauncherWindowController: NSObject, NSWindowDelegate {
    static let shared = LauncherWindowController()

    private let viewModel = LauncherViewModel()
    private var panel: FloatingHUDPanel?
    private var mountedStyle: WindowSurfaceStyle?
    private var mountedContentSize: NSSize = .zero
    private var localKeyMonitor: Any?
    private var idleReleaseWorkItem: DispatchWorkItem?
    private var previousApp: NSRunningApplication?
    var onOpenSettings: ((SettingsTab) -> Void)?

    private static let idleReleaseDelay: TimeInterval = 180

    private override init() {
        super.init()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle(mode: LauncherMode) {
        if isVisible && viewModel.mode == mode {
            hide()
        } else {
            show(mode: mode)
        }
    }

    func show(mode: LauncherMode) {
        idleReleaseWorkItem?.cancel()
        idleReleaseWorkItem = nil
        SelectionPopoverController.shared.dismiss(restoreFocus: false)

        if !isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = (front?.bundleIdentifier != Bundle.main.bundleIdentifier) ? front : nil
        }

        AppSearchService.shared.refreshIfNeeded()
        if AppSettingsStore.shared.data.resolvedClipboardRetentionPeriod != .forever {
            ClipboardManager.shared.applyRetentionPolicy()
        }
        viewModel.reset(mode: mode)

        let screen = AdaptiveWindowMetrics.activeScreen()
        let desiredSize = AdaptiveWindowMetrics.launcherSize(for: screen)
        let desiredStyle = AppSettingsStore.shared.data.resolvedSurfaceStyle
        if panel == nil || mountedStyle != desiredStyle {
            panel?.delegate = nil
            panel?.contentView = nil
            panel?.orderOut(nil)
            panel = nil
            createPanel(contentSize: desiredSize)
        } else if let panel, mountedContentSize != desiredSize {
            NativeHUDChrome.updateContentSize(desiredSize, in: panel)
            mountedContentSize = desiredSize
        }

        guard let panel else { return }
        centerPanelOnActiveScreen(panel)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        installKeyMonitor()
        focusSearchField()
    }

    private func focusSearchField(moveCursorToEnd: Bool = false) {
        viewModel.requestSearchFocus()
        guard let panel else { return }
        DispatchQueue.main.async { [weak self, weak panel] in
            guard let self, let panel, panel.isVisible else { return }
            guard !(self.viewModel.mode == .snippets && self.viewModel.isEditingSnippet) else { return }
            guard !self.viewModel.isPresentingSecretPrompt else { return }
            if let field = Self.findFirstEditableTextField(in: panel.contentView) {
                panel.makeFirstResponder(field)
                if moveCursorToEnd {
                    DispatchQueue.main.async {
                        if let editor = field.currentEditor() {
                            let length = (field.stringValue as NSString).length
                            editor.selectedRange = NSRange(location: length, length: 0)
                        }
                    }
                }
            }
        }
    }

    private func focusSecretPromptTitleField(attempt: Int = 0) {
        guard let panel else { return }
        DispatchQueue.main.async { [weak self, weak panel] in
            guard let self, let panel, panel.isVisible, self.viewModel.isPresentingSecretPrompt else { return }
            if let field = self.secretPromptFields(in: panel.contentView).title {
                panel.makeFirstResponder(field)
                DispatchQueue.main.async {
                    if let editor = field.currentEditor() {
                        let length = (field.stringValue as NSString).length
                        editor.selectedRange = NSRange(location: length, length: 0)
                    }
                }
            } else if attempt < 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                    self?.focusSecretPromptTitleField(attempt: attempt + 1)
                }
            }
        }
    }

    private func toggleSecretPromptFieldFocus() {
        guard let panel else { return }
        let fields = secretPromptFields(in: panel.contentView)
        guard let titleField = fields.title, let keywordField = fields.keyword else { return }
        let responder = panel.firstResponder
        let isInTitle = (responder === titleField || responder === titleField.currentEditor())
        let target = isInTitle ? keywordField : titleField
        panel.makeFirstResponder(target)
        DispatchQueue.main.async {
            if let editor = target.currentEditor() {
                let length = (target.stringValue as NSString).length
                editor.selectedRange = NSRange(location: length, length: 0)
            }
        }
    }

    private func secretPromptFields(in root: NSView?) -> (title: NSTextField?, keyword: NSTextField?) {
        let all = Self.allEditableTextFields(in: root)
        let titleByPlaceholder = all.first {
            $0.placeholderString?.hasPrefix("标题") == true
                || $0.placeholderAttributedString?.string.hasPrefix("标题") == true
        }
        let keywordByPlaceholder = all.first {
            $0.placeholderString?.hasPrefix("快捷标签") == true
                || $0.placeholderAttributedString?.string.hasPrefix("快捷标签") == true
        }
        let title = titleByPlaceholder ?? (all.count >= 2 ? all[all.count - 2] : nil)
        let keyword = keywordByPlaceholder ?? (all.count >= 3 ? all[all.count - 1] : nil)
        return (title, keyword)
    }

    private static func findFirstEditableTextField(in view: NSView?) -> NSTextField? {
        allEditableTextFields(in: view).first
    }

    private static func allEditableTextFields(in view: NSView?) -> [NSTextField] {
        guard let view, !view.isHidden else { return [] }
        var result: [NSTextField] = []
        if let tf = view as? NSTextField, tf.isEditable && tf.isEnabled {
            result.append(tf)
        }
        for subview in view.subviews {
            result.append(contentsOf: allEditableTextFields(in: subview))
        }
        return result
    }

    func hide(restoreFocus: Bool = true) {
        removeKeyMonitor()
        guard let panel, panel.isVisible else {
            previousApp = nil
            return
        }
        viewModel.deactivate()
        panel.orderOut(nil)
        scheduleIdleRelease()

        if restoreFocus, let targetApp = previousApp, !targetApp.isTerminated {
            if NSApp.isActive {
                NSApp.yieldActivation(to: targetApp)
            }
            if !targetApp.isActive {
                targetApp.activate()
            }
        }
        previousApp = nil
    }

    private func scheduleIdleRelease() {
        idleReleaseWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.releaseIdlePanel()
        }
        idleReleaseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleReleaseDelay, execute: work)
    }

    private func releaseIdlePanel() {
        idleReleaseWorkItem = nil
        guard !isVisible else { return }
        if let existing = panel {
            existing.delegate = nil
            existing.contentView = nil
            existing.orderOut(nil)
        }
        panel = nil
        mountedStyle = nil
        mountedContentSize = .zero
        ClipboardManager.shared.clearThumbnailCache()
        viewModel.releaseClipboardCaches()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let resignedWindow = notification.object as? NSWindow,
              resignedWindow === panel,
              isVisible else {
            return
        }
        hide(restoreFocus: false)
    }

    private func createPanel(contentSize: NSSize) {
        let style = AppSettingsStore.shared.data.resolvedSurfaceStyle
        let radius: CGFloat = 24

        let p = FloatingHUDPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.delegate = self

        let rootView = LauncherView(
            viewModel: viewModel,
            onExecuteSearchItem: { [weak self] item, isCommand in
                self?.executeSearchItem(item, commandPressed: isCommand)
            },
            onPasteClipboardItem: { [weak self] item, autoPaste in
                self?.pasteClipboardItem(item, autoPaste: autoPaste)
            },
            onExecuteClipboardAction: { [weak self] action in
                self?.executeClipboardAction(action)
            },
            onPasteSnippetItem: { [weak self] item, autoPaste in
                self?.pasteSnippetItem(item, autoPaste: autoPaste)
            },
            onOpenSettings: { [weak self] in
                self?.hide(restoreFocus: false)
                self?.onOpenSettings?(.general)
            },
            onDismiss: { [weak self] in
                self?.hide()
            },
            onFocusSearchField: { [weak self] in
                self?.focusSearchField()
            },
            onFocusSearchFieldEnd: { [weak self] in
                self?.focusSearchField(moveCursorToEnd: true)
            }
        )

        NativeHUDChrome.mount(
            rootView: rootView,
            in: p,
            contentSize: contentSize,
            cornerRadius: radius,
            shadowInset: NativeHUDChrome.standardShadowInset,
            shadowRadius: 18,
            shadowYOffset: 8
        )
        self.mountedStyle = style
        self.mountedContentSize = contentSize
        self.panel = p
    }

    private func centerPanelOnActiveScreen(_ panel: NSPanel) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.midY - size.height / 2 + visible.height * 0.08
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func executeSearchItem(_ item: LauncherResultItem, commandPressed: Bool) {
        switch item {
        case .chineseNumeral(_, let value, _):
            ClipboardManager.shared.copyPlainText(value, recordInHistory: true)
            viewModel.showToast("已复制：\(value)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.hide()
            }

        case .timeConversion(_, let value, _):
            ClipboardManager.shared.copyPlainText(value, recordInHistory: true)
            viewModel.showToast("已复制：\(value)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.hide()
            }

        case .textTransform(let candidate, _):
            ClipboardManager.shared.copyPlainText(candidate.output, recordInHistory: true)
            viewModel.showToast("已复制：\(candidate.badge)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.hide()
            }

        case .snippet(let item):
            pasteSnippetItem(item, autoPaste: AppSettingsStore.shared.data.clipboardAutoPaste)

        case .openClipboard:
            LauncherUsageStore.shared.recordUsage(for: item.id)
            viewModel.switchMode(.clipboard)
            focusSearchField()

        case .openSnippets:
            LauncherUsageStore.shared.recordUsage(for: item.id)
            viewModel.switchMode(.snippets)
            focusSearchField()

        case .openChineseNumeral:
            LauncherUsageStore.shared.recordUsage(for: item.id)
            viewModel.switchMode(.chineseNumeral)
            focusSearchField()

        case .openTimeConverter:
            LauncherUsageStore.shared.recordUsage(for: item.id)
            viewModel.switchMode(.timeConverter)
            focusSearchField()

        case .enterCleanMode:
            LauncherUsageStore.shared.recordUsage(for: item.id)
            let prev = previousApp
            hide(restoreFocus: false)
            DispatchQueue.main.async {
                CleanModeController.shared.enter(previousApp: prev)
            }

        case .openSettings(let tab, _, _):
            LauncherUsageStore.shared.recordUsage(for: item.id)
            hide(restoreFocus: false)
            onOpenSettings?(tab)

        case .app(let entry):
            hide(restoreFocus: false)
            if commandPressed {
                AppSearchService.shared.revealInFinder(entry)
            } else {
                AppSearchService.shared.launch(entry)
            }
        }
    }

    private func pasteClipboardItem(_ item: ClipboardItem, autoPaste: Bool) {
        ClipboardManager.shared.copyItemToPasteboard(item)
        hide(restoreFocus: true)

        guard autoPaste, AccessibilityHelper.isTrusted else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            ClipboardManager.shared.simulatePaste()
        }
    }

    private func pasteSnippetItem(_ item: SnippetItem, autoPaste: Bool) {
        SnippetStore.shared.recordUsage(item)

        // Use concealed pasteboard write so bank cards / API keys NEVER appear in Clipboard History
        ClipboardManager.shared.copyConcealedText(item.content, autoClearAfter: 15)
        hide(restoreFocus: true)

        guard autoPaste, AccessibilityHelper.isTrusted else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            ClipboardManager.shared.simulatePaste()
        }
    }

    private func executeClipboardAction(_ action: ClipboardMenuAction) {
        if action.requiresConfirmation && viewModel.armedDestructiveAction != action.kind {
            viewModel.armedDestructiveAction = action.kind
            return
        }

        switch action.kind {
        case .paste:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem {
                pasteClipboardItem(item, autoPaste: true)
            }

        case .copyOnly:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem {
                ClipboardManager.shared.copyItemToPasteboard(item)
                viewModel.showToast("已复制到剪切板", style: .success)
            }
            focusSearchField()

        case .addAsMemo:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem {
                viewModel.addClipboardItemToSnippets(item)
            }
            focusSearchField()

        case .addAsSecret:
            if let item = viewModel.selectedClipboardItem,
               viewModel.startClipboardSecretPrompt(for: item) {
                focusSecretPromptTitleField()
            } else {
                viewModel.closeClipboardActionMenu()
                focusSearchField()
            }

        case .revealInFinder:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem,
               let paths = item.filePaths, !paths.isEmpty {
                let urls = paths.map { URL(fileURLWithPath: $0) }
                hide(restoreFocus: false)
                NSWorkspace.shared.activateFileViewerSelecting(urls)
            } else {
                focusSearchField()
            }

        case .togglePin:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem {
                ClipboardManager.shared.togglePin(item)
            }
            focusSearchField()

        case .deleteItem:
            viewModel.closeClipboardActionMenu()
            if let item = viewModel.selectedClipboardItem {
                ClipboardManager.shared.delete(item)
                viewModel.showToast("已删除该条记录", style: .success)
            }
            focusSearchField()

        case .clearUnpinned:
            let count = ClipboardManager.shared.items.filter { !$0.isPinned }.count
            viewModel.closeClipboardActionMenu()
            ClipboardManager.shared.clearUnpinned()
            viewModel.showToast("已清空 \(count) 条未置顶记录", style: .success)
            focusSearchField()

        case .clearAll:
            viewModel.closeClipboardActionMenu()
            ClipboardManager.shared.clearAll()
            viewModel.showToast("已清空全部剪切板历史", style: .success)
            focusSearchField()
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // When presenting the lightweight "Add as Masked Secret" naming card in Clipboard mode
            if self.viewModel.mode == .clipboard && self.viewModel.isPresentingSecretPrompt {
                let hasMarkedText = (self.panel?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
                if hasMarkedText {
                    return event
                }
                if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter (or Cmd+Enter)
                    if !event.isARepeat {
                        self.viewModel.confirmClipboardSecretPrompt()
                        self.focusSearchField()
                    }
                    return nil
                }
                if event.keyCode == 53 { // Escape
                    self.viewModel.cancelClipboardSecretPrompt()
                    self.focusSearchField()
                    return nil
                }
                if event.keyCode == 48 { // Tab -> toggle strictly between Title and Keyword fields
                    self.toggleSecretPromptFieldFocus()
                    return nil
                }
                return event
            }

            // When Clipboard Cmd+K Action Menu is open
            if self.viewModel.mode == .clipboard && self.viewModel.isClipboardActionMenuOpen {
                switch event.keyCode {
                case 126: // Up Arrow
                    self.viewModel.moveClipboardActionMenuSelection(delta: -1)
                    return nil
                case 125: // Down Arrow
                    self.viewModel.moveClipboardActionMenuSelection(delta: 1)
                    return nil
                case 36, 76: // Return / Enter
                    if !event.isARepeat, let action = self.viewModel.selectedClipboardAction {
                        self.executeClipboardAction(action)
                    }
                    return nil
                case 53: // Escape -> close action menu
                    self.viewModel.closeClipboardActionMenu()
                    self.focusSearchField()
                    return nil
                case 40 where flags.contains(.command): // Cmd+K -> toggle close
                    if !event.isARepeat {
                        self.viewModel.closeClipboardActionMenu()
                        self.focusSearchField()
                    }
                    return nil
                case 35 where flags.contains(.command): // Cmd+P -> pin immediately
                    self.viewModel.closeClipboardActionMenu()
                    if let item = self.viewModel.selectedClipboardItem {
                        ClipboardManager.shared.togglePin(item)
                    }
                    self.focusSearchField()
                    return nil
                case 35 where flags.contains(.option) && !flags.contains(.command) && !flags.contains(.control) && !flags.contains(.shift): // Opt+P -> memo immediately
                    if !event.isARepeat {
                        self.viewModel.closeClipboardActionMenu()
                        if let item = self.viewModel.selectedClipboardItem {
                            self.viewModel.addClipboardItemToSnippets(item)
                        }
                        self.focusSearchField()
                    }
                    return nil
                case 51 where flags.contains(.command): // Cmd+Delete -> delete item immediately
                    self.viewModel.closeClipboardActionMenu()
                    if let item = self.viewModel.selectedClipboardItem {
                        ClipboardManager.shared.delete(item)
                        self.viewModel.showToast("已删除该条记录", style: .success)
                    }
                    self.focusSearchField()
                    return nil
                case 15 where flags.contains(.command): // Cmd+R -> refresh current time in Time Converter mode
                if self.viewModel.mode == .timeConverter {
                    self.viewModel.refreshTimeConverterNow()
                    return nil
                }
                return event

            case 43 where flags.contains(.command): // Cmd+, -> open Settings
                    self.viewModel.closeClipboardActionMenu()
                    self.hide(restoreFocus: false)
                    self.onOpenSettings?(.general)
                    return nil
                default:
                    // Consume stray keystrokes so background search query is not modified behind menu
                    return nil
                }
            }

            // When editing a snippet inline, allow normal cursor/newline typing and only intercept Cmd+Enter & Esc
            if self.viewModel.mode == .snippets && self.viewModel.isEditingSnippet {
                if (event.keyCode == 36 || event.keyCode == 76) && flags.contains(.command) {
                    self.viewModel.saveDraftSnippet()
                    return nil
                }
                if event.keyCode == 53 {
                    self.viewModel.cancelEditingSnippet()
                    return nil
                }
                return event
            }

            switch event.keyCode {
            case 126: // Up Arrow
                self.viewModel.moveSelection(delta: -1)
                return nil

            case 125: // Down Arrow
                self.viewModel.moveSelection(delta: 1)
                return nil

            case 48: // Tab -> cycle between Search & Clipboard mode
                self.viewModel.switchMode(self.viewModel.mode == .search ? .clipboard : .search)
                self.focusSearchField()
                return nil

            case 36, 76: // Return / Enter
                switch self.viewModel.mode {
                case .search:
                    let items = self.viewModel.searchResults
                    if items.indices.contains(self.viewModel.selectedIndex) {
                        self.executeSearchItem(items[self.viewModel.selectedIndex], commandPressed: flags.contains(.command))
                    }
                case .chineseNumeral:
                    let items = self.viewModel.numeralModeItems
                    if items.indices.contains(self.viewModel.selectedIndex) {
                        self.executeSearchItem(items[self.viewModel.selectedIndex], commandPressed: false)
                    }
                case .timeConverter:
                    let items = self.viewModel.timeConverterItems
                    if items.indices.contains(self.viewModel.selectedIndex) {
                        self.executeSearchItem(items[self.viewModel.selectedIndex], commandPressed: false)
                    }
                case .clipboard:
                    let autoPaste = AppSettingsStore.shared.data.clipboardAutoPaste && !flags.contains(.shift)
                    self.viewModel.pasteWhenReady { [weak self] item in
                        self?.pasteClipboardItem(item, autoPaste: autoPaste)
                    }
                case .snippets:
                    if let item = self.viewModel.selectedSnippetItem {
                        let autoPaste = AppSettingsStore.shared.data.clipboardAutoPaste && !flags.contains(.shift)
                        self.pasteSnippetItem(item, autoPaste: autoPaste)
                    }
                }
                return nil

            case 53: // Escape
                if !self.viewModel.query.isEmpty {
                    self.viewModel.query = ""
                } else if self.viewModel.mode != .search {
                    self.viewModel.switchMode(.search)
                    self.focusSearchField()
                } else {
                    self.hide()
                }
                return nil

            case 45 where flags.contains(.command): // Cmd+N -> new snippet
                if self.viewModel.mode == .snippets {
                    self.viewModel.startNewSnippet()
                    return nil
                }
                return event

            case 14 where flags.contains(.command): // Cmd+E -> edit selected snippet
                if self.viewModel.mode == .snippets, let item = self.viewModel.selectedSnippetItem {
                    self.viewModel.startEditingSnippet(item)
                    return nil
                }
                return event

            case 35 where flags.contains(.command): // Cmd+P -> pin clipboard or snippet item
                if self.viewModel.mode == .clipboard, let item = self.viewModel.selectedClipboardItem {
                    ClipboardManager.shared.togglePin(item)
                    return nil
                }
                if self.viewModel.mode == .snippets, let item = self.viewModel.selectedSnippetItem {
                    SnippetStore.shared.togglePin(item)
                    return nil
                }
                return event

            case 35 where flags.contains(.option) && !flags.contains(.command) && !flags.contains(.control) && !flags.contains(.shift): // Opt+P -> add clipboard text item as memo
                if self.viewModel.mode == .clipboard {
                    if !event.isARepeat, let item = self.viewModel.selectedClipboardItem {
                        self.viewModel.addClipboardItemToSnippets(item)
                    }
                    return nil
                }
                return event

            case 51 where flags.contains(.command): // Cmd+Delete -> delete clipboard or snippet item
                if self.viewModel.mode == .clipboard, let item = self.viewModel.selectedClipboardItem {
                    ClipboardManager.shared.delete(item)
                    return nil
                }
                if self.viewModel.mode == .snippets, let item = self.viewModel.selectedSnippetItem {
                    SnippetStore.shared.delete(item)
                    return nil
                }
                return event

            case 8 where flags.contains(.command): // Cmd+C -> copy without auto-paste
                if self.viewModel.mode == .clipboard, let item = self.viewModel.selectedClipboardItem {
                    if self.viewModel.query.isEmpty {
                        ClipboardManager.shared.copyItemToPasteboard(item)
                        self.viewModel.showToast("已复制到剪切板")
                        return nil
                    }
                }
                if self.viewModel.mode == .snippets, let item = self.viewModel.selectedSnippetItem {
                    if self.viewModel.query.isEmpty {
                        ClipboardManager.shared.copyConcealedText(item.content, autoClearAfter: 15)
                        self.viewModel.showToast("已安全复制（15秒后自动清空）")
                        return nil
                    }
                }
                return event

            case 40 where flags.contains(.command): // Cmd+K -> open clipboard action menu
                if self.viewModel.mode == .clipboard {
                    if !event.isARepeat {
                        self.viewModel.toggleClipboardActionMenu()
                    }
                    return nil
                }
                return event

            case 15 where flags.contains(.command): // Cmd+R -> refresh current time in Time Converter mode
                if self.viewModel.mode == .timeConverter {
                    self.viewModel.refreshTimeConverterNow()
                    return nil
                }
                return event

            case 43 where flags.contains(.command): // Cmd+, -> open Settings
                self.hide(restoreFocus: false)
                self.onOpenSettings?(.general)
                return nil

            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
