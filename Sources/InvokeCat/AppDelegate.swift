import AppKit
import InvokeCatCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var selectionToggleMenuItem: NSMenuItem?
    private var accessibilityMenuItem: NSMenuItem?

    private enum HotKeyID {
        static let launcher: UInt32 = 1
        static let clipboard: UInt32 = 2
        static let selection: UInt32 = 3
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupMenuBar()
        wireControllers()
        registerHotKeys()

        // Start core background services
        _ = AppSearchService.shared
        ClipboardManager.shared.startMonitoring()
        HelperManager.shared.ensureRunningIfInstalled()
        MouseSelectionMonitor.shared.start()

        // Show first-launch Helper & Accessibility onboarding wizard when Helper is not installed or not yet authorized
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            HelperManager.shared.refreshState()
            let helperReady = HelperManager.shared.isRunning && HelperManager.shared.isHelperAXTrusted
            let hasCompleted = AppSettingsStore.shared.data.hasCompletedOnboarding ?? false
            if !helperReady && (!hasCompleted || !HelperManager.shared.isInstalled) {
                OnboardingWindowController.shared.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.unregisterAll()
        ClipboardManager.shared.stopMonitoring()
        MouseSelectionMonitor.shared.stop()
    }

    func applicationDidResignActive(_ notification: Notification) {
        if LauncherWindowController.shared.isVisible {
            LauncherWindowController.shared.hide()
        }
    }

    private func wireControllers() {
        LauncherWindowController.shared.onOpenSettings = { tab in
            SettingsWindowController.shared.show(tab: tab)
        }

        SelectionPopoverController.shared.onOpenSettings = {
            SettingsWindowController.shared.show(tab: .translation)
        }

        SettingsWindowController.shared.onHotKeysChanged = { [weak self] in
            self?.registerHotKeys()
            self?.refreshMenuTitles()
        }

        HelperManager.shared.onTextSelected = { text, point, immediateExpand in
            Task { @MainActor in
                guard !LauncherWindowController.shared.isVisible else { return }
                SelectionPopoverController.shared.handleTextSelected(text, at: point, immediateExpand: immediateExpand)
            }
        }

        HelperManager.shared.onMouseDownOutside = {
            Task { @MainActor in
                SelectionPopoverController.shared.dismiss(restoreFocus: false)
            }
        }

        // Fallback local monitor (only active when external Helper is not running)
        MouseSelectionMonitor.shared.onTextSelected = { text, point, immediateExpand in
            Task { @MainActor in
                guard !HelperManager.shared.isRunning else { return }
                guard !LauncherWindowController.shared.isVisible else { return }
                SelectionPopoverController.shared.handleTextSelected(text, at: point, immediateExpand: immediateExpand)
            }
        }

        MouseSelectionMonitor.shared.onMouseDownOutsideApp = {
            Task { @MainActor in
                SelectionPopoverController.shared.dismiss(restoreFocus: false)
            }
        }
    }

    private func registerHotKeys() {
        let settings = AppSettingsStore.shared.data
        HotKeyManager.shared.register(id: HotKeyID.launcher, combo: settings.launcherHotKey) {
            Task { @MainActor in
                LauncherWindowController.shared.toggle(mode: .search)
            }
        }
        HotKeyManager.shared.register(id: HotKeyID.clipboard, combo: settings.clipboardHotKey) {
            Task { @MainActor in
                LauncherWindowController.shared.toggle(mode: .clipboard)
            }
        }
        if settings.selectionEnabled && settings.resolvedTriggerMode == .hotKey {
            HotKeyManager.shared.register(id: HotKeyID.selection, combo: settings.resolvedSelectionHotKey) {
                Task { @MainActor in
                    guard !LauncherWindowController.shared.isVisible else { return }
                    HelperManager.shared.requestCaptureSelection()
                }
            }
        } else {
            HotKeyManager.shared.unregister(id: HotKeyID.selection)
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "偏好设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 InvokeCat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit Menu (required for Cmd+C / Cmd+V / Cmd+X / Cmd+A / Cmd+Z in all TextFields!)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window Menu (Cmd+W to close Settings window)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let symbol = NSImage(systemSymbolName: "cat.fill", accessibilityDescription: "InvokeCat")
            symbol?.isTemplate = true
            button.image = symbol
            button.toolTip = "InvokeCat"
        }

        let menu = NSMenu()
        menu.delegate = self

        let openLauncher = NSMenuItem(
            title: "打开启动器 (\(AppSettingsStore.shared.data.launcherHotKey.displayString))",
            action: #selector(menuOpenLauncher),
            keyEquivalent: ""
        )
        openLauncher.target = self
        menu.addItem(openLauncher)

        let openClipboard = NSMenuItem(
            title: "剪切板历史 (\(AppSettingsStore.shared.data.clipboardHotKey.displayString))",
            action: #selector(menuOpenClipboard),
            keyEquivalent: ""
        )
        openClipboard.target = self
        menu.addItem(openClipboard)

        let openSnippets = NSMenuItem(
            title: "加密常用词 / 备忘…",
            action: #selector(menuOpenSnippets),
            keyEquivalent: ""
        )
        openSnippets.target = self
        menu.addItem(openSnippets)

        menu.addItem(.separator())

        let toggleSelection = NSMenuItem(
            title: "启用鼠标划词翻译/解码",
            action: #selector(menuToggleSelection),
            keyEquivalent: ""
        )
        toggleSelection.target = self
        toggleSelection.state = AppSettingsStore.shared.data.selectionEnabled ? .on : .off
        selectionToggleMenuItem = toggleSelection
        menu.addItem(toggleSelection)

        let axItem = NSMenuItem(
            title: "辅助功能权限状态",
            action: #selector(menuOpenAccessibility),
            keyEquivalent: ""
        )
        axItem.target = self
        accessibilityMenuItem = axItem
        menu.addItem(axItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "偏好设置…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: "退出 InvokeCat",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    private func refreshMenuTitles() {
        guard let menu = statusItem?.menu else { return }
        let settings = AppSettingsStore.shared.data
        if menu.items.count >= 2 {
            menu.items[0].title = "打开启动器 (\(settings.launcherHotKey.displayString))"
            menu.items[1].title = "剪切板历史 (\(settings.clipboardHotKey.displayString))"
        }
        selectionToggleMenuItem?.state = settings.selectionEnabled ? .on : .off
        let trusted = HelperManager.shared.isEffectiveAccessibilityReady
        accessibilityMenuItem?.title = trusted
            ? "✓ Helper 与权限已就绪"
            : "⚠ Helper 安装与权限引导…"
    }

    @objc private func menuOpenLauncher() {
        LauncherWindowController.shared.show(mode: .search)
    }

    @objc private func menuOpenClipboard() {
        LauncherWindowController.shared.show(mode: .clipboard)
    }

    @objc private func menuOpenSnippets() {
        LauncherWindowController.shared.show(mode: .snippets)
    }

    @objc private func menuToggleSelection() {
        AppSettingsStore.shared.data.selectionEnabled.toggle()
        refreshMenuTitles()
    }

    @objc private func menuOpenAccessibility() {
        OnboardingWindowController.shared.show()
    }

    @objc private func menuOpenSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        refreshMenuTitles()
    }
}
