import AppKit
import Combine
import InvokeCatCore
import os.log

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
        state = checked ? .on : .off
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var workspaceActivationObserver: NSObjectProtocol?
    private var settingsCancellable: AnyCancellable?
    private var registeredAppFocusIDs: Set<UInt32> = []
    private var lastObservedAppFocusRules: [AppFocusHotKeyRule] = []

    private enum HotKeyID {
        static let launcher: UInt32 = 1
        static let clipboard: UInt32 = 2
        static let selection: UInt32 = 3
        static let appFocusBase: UInt32 = 100
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Terminate any legacy InvokeCatHelper process from older builds so events don't double-fire.
        terminateLegacyHelperIfRunning()

        setupMainMenu()
        setupMenuBar()

        // Register hotkeys & start local automation BEFORE wireControllers() (which may block on Keychain ACL prompts).
        registerHotKeys()
        WiFiSpeakerController.shared.start()
        wireControllers()

        // Start core background services
        _ = AppSearchService.shared
        ClipboardManager.shared.startMonitoring()
        MouseSelectionMonitor.shared.start()
        InputSourceManager.shared.start()
        CloudSyncManager.shared.start()
        UpdateManager.shared.start()

        lastObservedAppFocusRules = AppSettingsStore.shared.data.resolvedAppFocusRules
        settingsCancellable = AppSettingsStore.shared.$data
            .receive(on: RunLoop.main)
            .sink { [weak self] newData in
                guard let self else { return }
                if newData.resolvedAppFocusRules != self.lastObservedAppFocusRules {
                    self.lastObservedAppFocusRules = newData.resolvedAppFocusRules
                    self.registerHotKeys()
                }
            }

        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                SelectionPopoverController.shared.dismiss(restoreFocus: false)
                if LauncherWindowController.shared.isVisible {
                    LauncherWindowController.shared.hide(restoreFocus: false)
                }
            }
        }

        // Show first-launch Accessibility onboarding wizard or post-update permission reminder
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            UpdateManager.shared.handlePostUpdateAccessibilityIfNeeded()
            let trusted = AccessibilityHelper.isTrusted
            let hasCompleted = AppSettingsStore.shared.data.hasCompletedOnboarding ?? false
            if !trusted && !hasCompleted {
                OnboardingWindowController.shared.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let observer = workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceActivationObserver = nil
        }
        CleanModeController.shared.exit(animated: false)
        HotKeyManager.shared.unregisterAll()
        ClipboardManager.shared.stopMonitoring()
        MouseSelectionMonitor.shared.stop()
        InputSourceManager.shared.stop()
        CloudSyncManager.shared.stop()
        UpdateManager.shared.stop()
        WiFiSpeakerController.shared.stop()
        settingsCancellable?.cancel()
    }

    func applicationDidResignActive(_ notification: Notification) {
        if LauncherWindowController.shared.isVisible {
            LauncherWindowController.shared.hide(restoreFocus: false)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        SelectionPopoverController.shared.dismiss(restoreFocus: false)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if SettingsWindowController.shared.deminiaturizeIfNeeded() {
            return false
        }
        if OnboardingWindowController.shared.deminiaturizeIfNeeded() {
            return false
        }
        return true
    }

    private func terminateLegacyHelperIfRunning() {
        let legacyHelpers = NSRunningApplication.runningApplications(withBundleIdentifier: "com.invokecat.helper")
        for app in legacyHelpers {
            app.terminate()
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
        }

        CloudSyncManager.shared.onRemoteSettingsApplied = { [weak self] in
            self?.registerHotKeys()
            ClipboardManager.shared.applyRetentionPolicy()
        }

        MouseSelectionMonitor.shared.onTextSelected = { text, point, immediateExpand in
            Task { @MainActor in
                guard !LauncherWindowController.shared.isVisible else { return }
                guard !CleanModeController.shared.isActive else { return }
                SelectionPopoverController.shared.handleTextSelected(text, at: point, immediateExpand: immediateExpand)
            }
        }

        MouseSelectionMonitor.shared.onMouseDownOutsideApp = {
            Task { @MainActor in
                SelectionPopoverController.shared.dismiss(restoreFocus: false)
                if LauncherWindowController.shared.isVisible {
                    LauncherWindowController.shared.hide(restoreFocus: false)
                }
            }
        }
    }

    private func registerHotKeys() {
        let settings = AppSettingsStore.shared.data
        HotKeyManager.shared.register(id: HotKeyID.launcher, combo: settings.launcherHotKey) {
            Task { @MainActor in
                guard !CleanModeController.shared.isActive else { return }
                LauncherWindowController.shared.toggle(mode: .search)
            }
        }
        HotKeyManager.shared.register(id: HotKeyID.clipboard, combo: settings.clipboardHotKey) {
            Task { @MainActor in
                guard !CleanModeController.shared.isActive else { return }
                LauncherWindowController.shared.toggle(mode: .clipboard)
            }
        }
        if settings.selectionEnabled && settings.resolvedTriggerMode == .hotKey {
            HotKeyManager.shared.register(id: HotKeyID.selection, combo: settings.resolvedSelectionHotKey) {
                Task { @MainActor in
                    guard !LauncherWindowController.shared.isVisible else { return }
                    guard !CleanModeController.shared.isActive else { return }
                    MouseSelectionMonitor.shared.captureSelectionNow(immediateExpand: true)
                }
            }
        } else {
            HotKeyManager.shared.unregister(id: HotKeyID.selection)
        }

        var reserved = Set([settings.launcherHotKey, settings.clipboardHotKey])
        if settings.selectionEnabled && settings.resolvedTriggerMode == .hotKey {
            reserved.insert(settings.resolvedSelectionHotKey)
        }

        var nextIDs = Set<UInt32>()
        var usedCombos = reserved
        var registeredCount = 0
        for (index, rule) in settings.resolvedAppFocusRules.prefix(50).enumerated() {
            let trimmedID = rule.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty else { continue }
            guard !usedCombos.contains(rule.hotKey) else {
                NSLog("[InvokeCat] Skipping conflicting app-focus hotkey \(rule.hotKey.displayString) for \(trimmedID)")
                continue
            }
            usedCombos.insert(rule.hotKey)
            let hotKeyID = HotKeyID.appFocusBase + UInt32(index)
            nextIDs.insert(hotKeyID)
            let ok = HotKeyManager.shared.register(id: hotKeyID, combo: rule.hotKey) {
                Task { @MainActor in
                    guard !CleanModeController.shared.isActive else { return }
                    AppFocusService.toggle(bundleID: trimmedID)
                }
            }
            if ok { registeredCount += 1 }
        }
        Logger(subsystem: "com.invokecat.app", category: "Hotkeys").notice("App focus hotkeys registered: \(registeredCount, privacy: .public) (rules: \(settings.resolvedAppFocusRules.count, privacy: .public))")
        for staleID in registeredAppFocusIDs.subtracting(nextIDs) {
            HotKeyManager.shared.unregister(id: staleID)
        }
        registeredAppFocusIDs = nextIDs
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
        item.menu = menu
        self.statusItem = item
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let settings = AppSettingsStore.shared.data
        let inputManager = InputSourceManager.shared
        inputManager.refreshAvailableSources()
        let sources = inputManager.availableSources

        let openLauncher = NSMenuItem(
            title: "打开启动器 (\(settings.launcherHotKey.displayString))",
            action: #selector(menuOpenLauncher),
            keyEquivalent: ""
        )
        openLauncher.target = self
        menu.addItem(openLauncher)

        let openClipboard = NSMenuItem(
            title: "剪切板历史 (\(settings.clipboardHotKey.displayString))",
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

        // Input source auto-switching section (from InputPrimary)
        if let bundleID = inputManager.lastActiveBundleID {
            let currentItem = NSMenuItem(
                title: "“\(InputSourceManager.appName(for: bundleID))” 使用",
                action: nil,
                keyEquivalent: ""
            )
            currentItem.image = InputSourceManager.appIcon(for: bundleID)
            currentItem.submenu = makeInputSourceMenu(
                sources: sources,
                selected: settings.resolvedInputSourceRules[bundleID],
                noneTitle: "跟随默认"
            ) { sourceID in
                InputSourceManager.shared.setRule(bundleID: bundleID, sourceID: sourceID, applyIfCurrent: true)
            }
            menu.addItem(currentItem)
        }

        let defaultSourceItem = NSMenuItem(title: "其他应用默认使用", action: nil, keyEquivalent: "")
        defaultSourceItem.submenu = makeInputSourceMenu(
            sources: sources,
            selected: settings.defaultInputSourceID,
            noneTitle: "不切换"
        ) { sourceID in
            InputSourceManager.shared.setDefaultSource(sourceID)
        }
        menu.addItem(defaultSourceItem)

        let sortedRules = settings.resolvedInputSourceRules.sorted {
            InputSourceManager.appName(for: $0.key)
                .localizedStandardCompare(InputSourceManager.appName(for: $1.key)) == .orderedAscending
        }
        if !sortedRules.isEmpty {
            let rulesParent = NSMenuItem(title: "已设置输入法的应用 (\(sortedRules.count))", action: nil, keyEquivalent: "")
            let rulesSubmenu = NSMenu()
            for (bundleID, sourceID) in sortedRules {
                let sourceName = sources.first(where: { $0.id == sourceID })?.name ?? sourceID
                let ruleItem = NSMenuItem(
                    title: "\(InputSourceManager.appName(for: bundleID)) → \(sourceName)",
                    action: nil,
                    keyEquivalent: ""
                )
                ruleItem.image = InputSourceManager.appIcon(for: bundleID)
                ruleItem.submenu = makeInputSourceMenu(
                    sources: sources,
                    selected: sourceID,
                    noneTitle: "删除规则"
                ) { newID in
                    InputSourceManager.shared.setRule(bundleID: bundleID, sourceID: newID, applyIfCurrent: true)
                }
                rulesSubmenu.addItem(ruleItem)
            }
            rulesParent.submenu = rulesSubmenu
            menu.addItem(rulesParent)
        }

        menu.addItem(.separator())

        // Clean mode standalone entry
        let cleanItem = ClosureMenuItem("清洁模式（锁屏与键盘）") {
            DispatchQueue.main.async {
                CleanModeController.shared.enter()
            }
        }
        menu.addItem(cleanItem)

        menu.addItem(.separator())

        let toggleSelection = NSMenuItem(
            title: "启用鼠标划词翻译/解码",
            action: #selector(menuToggleSelection),
            keyEquivalent: ""
        )
        toggleSelection.target = self
        toggleSelection.state = settings.selectionEnabled ? .on : .off
        menu.addItem(toggleSelection)

        let trusted = AccessibilityHelper.isTrusted
        let axItem = NSMenuItem(
            title: trusted ? "✓ 辅助功能权限已就绪" : "⚠ 授予辅助功能权限…",
            action: #selector(menuOpenAccessibility),
            keyEquivalent: ""
        )
        axItem.target = self
        menu.addItem(axItem)

        menu.addItem(.separator())

        let updateTitle: String
        if let release = UpdateManager.shared.availableRelease {
            updateTitle = "发现新版本 \(release.displayVersion) · 立即更新…"
        } else {
            updateTitle = "检查更新… (\(UpdateManager.shared.displayCurrentVersion))"
        }
        let updateItem = NSMenuItem(
            title: updateTitle,
            action: #selector(menuCheckForUpdates),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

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
    }

    private func makeInputSourceMenu(
        sources: [InputSourceInfo],
        selected: String?,
        noneTitle: String,
        onSelect: @escaping (String?) -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(noneTitle, checked: selected == nil) {
            onSelect(nil)
        })
        menu.addItem(.separator())
        for source in sources {
            menu.addItem(ClosureMenuItem(source.name, checked: source.id == selected) {
                onSelect(source.id)
            })
        }
        return menu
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
        registerHotKeys()
    }

    @objc private func menuOpenAccessibility() {
        OnboardingWindowController.shared.show()
    }

    @objc private func menuCheckForUpdates() {
        SettingsWindowController.shared.show(tab: .general)
        if !UpdateManager.shared.hasAvailableUpdate && !UpdateManager.shared.isBusy {
            Task { @MainActor in
                await UpdateManager.shared.checkForUpdates(userInitiated: true)
            }
        }
    }

    @objc private func menuOpenSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildStatusMenu(menu)
    }
}
