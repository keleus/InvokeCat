import AppKit
import Combine
import InvokeCatCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable, Hashable {
    case general
    case shortcuts
    case inputSource
    case automation
    case hosts
    case cleanMode
    case snippets
    case selection
    case translation
    case clipboard
    case sync

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .shortcuts: return "快捷键"
        case .inputSource: return "输入法"
        case .automation: return "自动化"
        case .hosts: return "Hosts 管理"
        case .cleanMode: return "清洁模式"
        case .snippets: return "常用词"
        case .selection: return "划词"
        case .translation: return "翻译渠道"
        case .clipboard: return "剪切板"
        case .sync: return "云同步"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "默认语言、开机启动、辅助功能权限与软件更新"
        case .shortcuts: return "在同一处设置启动器、剪切板、划词和应用窗口的全局快捷键"
        case .inputSource: return "按应用自动切换输入法，并可指定其他应用的默认输入法"
        case .automation: return "Wi-Fi 静音、耳机音量自动化，以及隐藏系统保护覆盖灵动岛与回退图标"
        case .hosts: return "可同时启用多个分组，修改 /etc/hosts 时需要管理员授权"
        case .cleanMode: return "全屏黑屏并锁定键盘与媒体键，方便擦拭键盘与屏幕"
        case .snippets: return "本地 AES-256-GCM 加密存储银行卡、API Key 与备忘，主启动器可直接搜索"
        case .selection: return "触发方式（悬停 / 点击 / 鼠标长按 / 快捷键）与按应用禁用"
        case .translation: return "管理内置词典、Bilibili、Google 与自定义多大模型渠道"
        case .clipboard: return "历史记录保留策略、自动粘贴与数据管理"
        case .sync: return "端到端加密同步偏好设置与常用词（支持 iCloud Drive 与自定义网盘目录）"
        }
    }

    var iconName: String {
        switch self {
        case .general: return "gearshape"
        case .shortcuts: return "command"
        case .inputSource: return "keyboard"
        case .automation: return "bolt"
        case .hosts: return "network"
        case .cleanMode: return "sparkles"
        case .snippets: return "lock.shield"
        case .selection: return "cursorarrow.click.2"
        case .translation: return "character.book.closed"
        case .clipboard: return "doc.on.clipboard"
        case .sync: return "icloud"
        }
    }

    var activeIconName: String {
        switch self {
        case .general: return "gearshape.fill"
        case .shortcuts: return "command.circle.fill"
        case .inputSource: return "keyboard.fill"
        case .automation: return "bolt.fill"
        case .hosts: return "network"
        case .cleanMode: return "sparkles"
        case .snippets: return "lock.shield.fill"
        case .selection: return "cursorarrow.click.2"
        case .translation: return "character.book.closed.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .sync: return "icloud.fill"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store = AppSettingsStore.shared
    @ObservedObject var appSearch = AppSearchService.shared
    @ObservedObject var inputSourceManager = InputSourceManager.shared
    @ObservedObject var snippetStore = SnippetStore.shared
    @ObservedObject var clipboardManager = ClipboardManager.shared
    @ObservedObject var cloudSync = CloudSyncManager.shared
    @ObservedObject var updateManager = UpdateManager.shared
    @ObservedObject var wifiSpeaker = WiFiSpeakerController.shared
    @ObservedObject var protectionIndicator = ProtectionIndicatorController.shared
    @Binding var selectedTab: SettingsTab
    let onHotKeysChanged: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var launchAtLogin = AccessibilityHelper.isLaunchAtLoginEnabled
    @State private var isAXTrusted = AccessibilityHelper.isTrusted
    @State private var newExcludedBundleID = ""
    @State private var confirmingClearHistory = false
    @State private var selectedAppToAddRule = ""
    @State private var selectedSourceToAddRule = ""
    @State private var newMuteSSID = ""
    @State private var newUnmuteSSID = ""
    @State private var expandedChannelID: UUID?
    @State private var testingChannelID: UUID?
    @State private var channelTestResults: [UUID: String] = [:]

    // Settings Snippets editor state
    @State private var newSnippetTitle = ""
    @State private var newSnippetKeyword = ""
    @State private var newSnippetContent = ""
    @State private var newSnippetSensitive = true
    @State private var revealedSettingsSnippetIDs: Set<UUID> = []
    @State private var editingSettingsSnippetID: UUID?
    @State private var editSnippetTitle = ""
    @State private var editSnippetKeyword = ""
    @State private var editSnippetContent = ""
    @State private var editSnippetSensitive = true
    @State private var editSnippetPinned = false

    // Cloud Sync editor state
    @State private var syncPassphraseInput = ""
    @State private var showSyncPassphrase = false
    @State private var copiedPassphraseFeedback = false

    private let permissionTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private var triggerModeBinding: Binding<SelectionTriggerMode> {
        Binding(
            get: { store.data.resolvedTriggerMode },
            set: { newMode in
                store.data.selectionTriggerMode = newMode
                store.data.selectionHoverToTrigger = (newMode == .hoverIcon)
                onHotKeysChanged()
            }
        )
    }

    private var mouseButtonBinding: Binding<SelectionMouseButton> {
        Binding(
            get: { store.data.resolvedSelectionMouseButton },
            set: { store.data.selectionMouseButton = $0 }
        )
    }

    private var longPressMsBinding: Binding<Int> {
        Binding(
            get: { store.data.resolvedSelectionLongPressMs },
            set: { store.data.selectionLongPressMs = $0 }
        )
    }

    private var bilibiliEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedBilibiliEnabled },
            set: { store.data.bilibiliEnabled = $0 }
        )
    }

    private var bilibiliModelBinding: Binding<BilibiliTranslateModel> {
        Binding(
            get: { store.data.resolvedBilibiliModel },
            set: { store.data.bilibiliModel = $0 }
        )
    }

    private var autoCheckUpdatesBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedAutoCheckUpdates },
            set: { store.data.autoCheckUpdates = $0 }
        )
    }

    var body: some View {
        let p = MD3Palette(colorScheme)
        HStack(spacing: 0) {
            navigationDrawer(p)
                .frame(width: 184)

            MD3VerticalDivider()

            detailPane(p)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, minHeight: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onReceive(permissionTimer) { _ in
            isAXTrusted = AccessibilityHelper.isTrusted
        }
        .onAppear {
            isAXTrusted = AccessibilityHelper.isTrusted
            inputSourceManager.refreshAvailableSources()
            cloudSync.refreshFolderMetadata()
            wifiSpeaker.refreshAvailableDevices()
        }
    }

    // MARK: - Material Design 3 Navigation Drawer

    private func navigationDrawer(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer().frame(height: 40)

            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(p.primaryContainer)
                        .frame(width: 28, height: 28)
                    Image(systemName: "cat.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(p.onPrimaryContainer)
                }
                Text("InvokeCat")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(p.onSurface)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(SettingsTab.allCases) { tab in
                        drawerItem(tab, p: p)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            HStack(spacing: 6) {
                Circle()
                    .fill(isAXTrusted ? p.success : p.warning)
                    .frame(width: 7, height: 7)
                Text(isAXTrusted ? "权限已就绪" : "辅助功能待授权")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isAXTrusted ? p.success : p.warning)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isAXTrusted ? p.successContainer.opacity(0.6) : p.surfaceContainer)
            )
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(p.surfaceContainerLow)
    }

    private func drawerItem(_ tab: SettingsTab, p: MD3Palette) -> some View {
        let active = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 10) {
                Image(systemName: active ? tab.activeIconName : tab.iconName)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? p.onSecondaryContainer : p.onSurfaceVariant)
                    .frame(width: 20)

                Text(tab.title)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? p.onSecondaryContainer : p.onSurfaceVariant)

                Spacer()

                if tab == .general && updateManager.hasAvailableUpdate {
                    Circle()
                        .fill(p.primary)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(
                Capsule()
                    .fill(active ? p.secondaryContainer : Color.clear)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Content Pane

    private func detailPane(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(selectedTab.title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(p.onSurface)
                Text(selectedTab.subtitle)
                    .font(MD3Typography.supporting)
                    .foregroundStyle(p.onSurfaceMuted)
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 14)

            MD3Divider()

            switch selectedTab {
            case .general: settingsPage { generalContent(p) }
            case .shortcuts:
                ShortcutSettingsView(
                    store: store, appSearch: appSearch, p: p,
                    showSelection: { selectedTab = .selection },
                    onHotKeysChanged: onHotKeysChanged
                )
            case .inputSource: settingsPage { inputSourceContent(p) }
            case .automation: settingsPage { automationContent(p) }
            case .hosts: settingsPage { HostsSettingsView(p: p) }
            case .cleanMode: settingsPage { cleanModeContent(p) }
            case .snippets: settingsPage { snippetsContent(p) }
            case .selection: settingsPage { selectionContent(p) }
            case .translation: settingsPage { translationContent(p) }
            case .clipboard: settingsPage { clipboardContent(p) }
            case .sync: settingsPage { cloudSyncContent(p) }
            }
        }
        .background(p.surface)
    }

    private func settingsPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14, content: content)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .scrollIndicators(.never)
    }

    // MARK: - General Content

    private func generalContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "系统与语言", p: p) {
                MD3SettingsRow(title: "目标翻译语言", p: p) {
                    MD3Dropdown(
                        selection: $store.data.targetLanguageOverride,
                        options: [
                            MD3DropdownOption("", title: "跟随系统（\(LanguageDetector.displayName(for: LanguageDetector.systemPreferredLanguageCode()))）"),
                            MD3DropdownOption("zh-Hans", title: "简体中文"),
                            MD3DropdownOption("zh-Hant", title: "繁体中文"),
                            MD3DropdownOption("en", title: "英语"),
                            MD3DropdownOption("ja", title: "日语"),
                            MD3DropdownOption("ko", title: "韩语")
                        ],
                        width: 220
                    )
                }

                MD3Divider()

                MD3SettingsRow(title: "开机自动启动", subtitle: "登录 macOS 时静默驻留顶部菜单栏", p: p) {
                    Toggle("", isOn: $launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                        .onChange(of: launchAtLogin) { _, enabled in
                            AccessibilityHelper.setLaunchAtLogin(enabled)
                        }
                }
            }

            MD3SettingsCard(title: "辅助功能权限", p: p) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isAXTrusted ? p.successContainer : p.surfaceContainer)
                            .frame(width: 34, height: 34)
                        Image(systemName: isAXTrusted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(isAXTrusted ? p.success : p.warning)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isAXTrusted ? "InvokeCat 辅助功能权限已授权" : "需要授予 InvokeCat 辅助功能权限")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(p.onSurface)
                        Text("用于鼠标划词、剪切板自动粘贴与清洁模式锁键盘。使用本机固定签名后，更新应用无需重复授权。")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceMuted)
                    }

                    Spacer()

                    if isAXTrusted {
                        Button("系统设置") {
                            AccessibilityHelper.openAccessibilitySettings()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())
                    } else {
                        HStack(spacing: 8) {
                            Button("重置旧记录") {
                                AccessibilityHelper.resetAccessibilityPermission()
                                AccessibilityHelper.requestPermissionPrompt()
                                AccessibilityHelper.openAccessibilitySettings()
                            }
                            .buttonStyle(MD3OutlinedButtonStyle())
                            .help("更新后如果列表中已勾选但功能无效，可点此清理旧签名记录后重新授权")

                            Button("前往授权") {
                                AccessibilityHelper.requestPermissionPrompt()
                                AccessibilityHelper.openAccessibilitySettings()
                            }
                            .buttonStyle(MD3FilledButtonStyle())
                        }
                    }
                }
            }

            updateSettingsCard(p)
        }
    }

    private func updateSettingsCard(_ p: MD3Palette) -> some View {
        MD3SettingsCard(title: "软件更新（GitHub Releases）", p: p) {
            MD3SettingsRow(
                title: "当前版本 \(updateManager.displayCurrentVersion)",
                subtitle: "从 github.com/keleus/InvokeCat 检查新版本；内置更新无需再次执行 xattr 命令",
                p: p
            ) {
                HStack(spacing: 8) {
                    Button("Releases") {
                        updateManager.openReleasesPage(release: updateManager.availableRelease)
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    switch updateManager.state {
                    case .checking:
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 22)
                    case let .available(release, asset):
                        Button("更新至 \(release.displayVersion)") {
                            updateManager.downloadAndInstall(release: release, asset: asset)
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    case .downloading:
                        Button("取消下载") {
                            updateManager.cancelDownload()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())
                    case .installing:
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 22)
                    default:
                        Button("检查更新") {
                            Task { @MainActor in
                                await updateManager.checkForUpdates(userInitiated: true)
                            }
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    }
                }
            }

            MD3Divider()

            MD3SettingsRow(
                title: "启动时自动检查更新",
                subtitle: "后台静默检查 GitHub 最新 Release 标签",
                p: p
            ) {
                Toggle("", isOn: autoCheckUpdatesBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(p.primary)
            }

            switch updateManager.state {
            case .idle:
                EmptyView()
            case .checking:
                MD3Divider()
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在查询 GitHub 最新 Release…")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                }
            case let .upToDate(version, checkedAt):
                MD3Divider()
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(p.success)
                    Text("当前已是最新版本（\(version)），检查于 \(Self.syncDateFormatter.string(from: checkedAt))")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                }
            case let .available(release, asset):
                MD3Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(p.primary)
                        Text("发现新版本 \(release.displayVersion)\(release.name.map { $0.isEmpty ? "" : " · \($0)" } ?? "")")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.onSurface)
                        if let asset {
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                    }

                    if let notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                        Text(notes)
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceVariant)
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(p.surfaceContainerLow)
                            )
                    }
                }
            case let .downloading(release, progress):
                MD3Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("正在下载 \(release.displayVersion)…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(p.onSurface)
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(p.onSurfaceVariant)
                    }
                    ProgressView(value: progress)
                        .tint(p.primary)
                }
            case let .installing(_, message):
                MD3Divider()
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(message)
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                }
            case let .failed(message):
                MD3Divider()
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(p.warning)
                    Text(message)
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Input Source Content

    private var inputSourceEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedInputSourceSwitchingEnabled },
            set: { store.data.inputSourceSwitchingEnabled = $0 }
        )
    }

    private var defaultInputSourceBinding: Binding<String> {
        Binding(
            get: { store.data.defaultInputSourceID ?? "" },
            set: { newValue in
                inputSourceManager.setDefaultSource(newValue.isEmpty ? nil : newValue)
            }
        )
    }

    // MARK: - Automation Content (Wi-Fi Speaker Mute & Headset Volume)

    private func ssidRuleEditor(
        title: String,
        subtitle: String,
        emptyHint: String,
        placeholder: String,
        ssids: [String],
        input: Binding<String>,
        onAdd: @escaping () -> Void,
        onRemove: @escaping (String) -> Void,
        p: MD3Palette
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(MD3Typography.rowTitle)
                    .foregroundStyle(p.onSurface)
                Text(subtitle)
                    .font(MD3Typography.caption)
                    .foregroundStyle(p.onSurfaceMuted)
            }

            HStack(spacing: 8) {
                TextField(placeholder, text: input)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                    .onSubmit {
                        if canAddSSIDs(input.wrappedValue, existing: ssids) { onAdd() }
                    }
                Menu {
                    if wifiSpeaker.nearbySSIDs.isEmpty {
                        Text(wifiSpeaker.isScanningWiFi ? "正在扫描附近 Wi-Fi…" : "暂无扫描结果，可点右侧刷新")
                    } else {
                        ForEach(wifiSpeaker.nearbySSIDs, id: \.self) { ssid in
                            let alreadyAdded = ssids.contains(ssid)
                            let label = alreadyAdded
                                ? "\(ssid)（已添加）"
                                : (ssid == wifiSpeaker.currentSSID ? "\(ssid)（当前连接）" : ssid)
                            Button(label) {
                                input.wrappedValue = ssid
                                onAdd()
                            }
                            .disabled(alreadyAdded)
                        }
                    }
                } label: {
                    Text(wifiSpeaker.isScanningWiFi ? "扫描中…" : "附近网络")
                }
                .fixedSize()
                .disabled(wifiSpeaker.isScanningWiFi)
                Button {
                    wifiSpeaker.scanNearbySSIDs()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(MD3OutlinedButtonStyle())
                .disabled(wifiSpeaker.isScanningWiFi)
                .help("刷新附近扫描到的 Wi-Fi 列表")
                Button("添加") { onAdd() }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .disabled(!canAddSSIDs(input.wrappedValue, existing: ssids))
                Spacer()
            }

            if wifiSpeaker.isScanningWiFi || !wifiSpeaker.nearbyScanHint.isEmpty {
                Text(wifiSpeaker.isScanningWiFi ? "正在扫描附近 Wi-Fi…" : wifiSpeaker.nearbyScanHint)
                    .font(MD3Typography.caption)
                    .foregroundStyle(p.onSurfaceMuted)
            }

            if ssids.isEmpty {
                Text(emptyHint)
                    .font(MD3Typography.caption)
                    .foregroundStyle(p.onSurfaceMuted)
            } else {
                ForEach(ssids, id: \.self) { ssid in
                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.primary)
                        Text(ssid)
                            .font(MD3Typography.rowTitle)
                            .foregroundStyle(p.onSurface)
                        Spacer()
                        Button {
                            onRemove(ssid)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                        .buttonStyle(.plain)
                        .help("删除此网络")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(p.surfaceContainer.opacity(0.6)))
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func canAddSSIDs(_ input: String, existing: [String]) -> Bool {
        let newOnes = AppSettingsData.parseSSIDList(input).filter { !existing.contains($0) }
        return !newOnes.isEmpty
    }

    private func addSSIDs(from input: String, existing raw: String, setter: (String) -> Void) {
        var list = AppSettingsData.parseSSIDList(raw)
        for item in AppSettingsData.parseSSIDList(input) where !list.contains(item) {
            list.append(item)
        }
        setter(list.joined(separator: ", "))
    }

    private func removeSSID(_ target: String, from raw: String, setter: (String) -> Void) {
        let filtered = AppSettingsData.parseSSIDList(raw).filter { $0 != target }
        setter(filtered.joined(separator: ", "))
    }

    private var wifiMuteEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedWifiSpeakerMuteEnabled },
            set: {
                store.data.wifiSpeakerMuteEnabled = $0
                if $0 { wifiSpeaker.ensureLocationPermission() }
                WiFiSpeakerController.shared.start()
            }
        )
    }

    private var headsetVolumeEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedAudioDeviceVolumeEnabled },
            set: { store.data.audioDeviceVolumeEnabled = $0 }
        )
    }

    private var protectionAutoHideBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedProtectionAutoHideLiveActivity },
            set: { store.data.protectionAutoHideLiveActivity = $0 }
        )
    }

    private var protectionMenuIconBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedProtectionHideMenuBarIcon },
            set: { store.data.protectionHideMenuBarIcon = $0 }
        )
    }

    private func protectionIndicatorCard(_ p: MD3Palette) -> some View {
        MD3SettingsCard(title: "保护覆盖灵动岛（macOS 27.3+）", p: p) {
            MD3SettingsRow(
                title: "自动隐藏保护覆盖灵动岛",
                subtitle: "隐藏应用使用辅助功能/事件监听时挖孔弹出的系统实时活动胶囊，新出现的应用也会自动隐藏",
                p: p
            ) {
                Toggle("", isOn: protectionAutoHideBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(p.primary)
            }

            MD3Divider()

            MD3SettingsRow(
                title: "同时隐藏菜单栏回退图标",
                subtitle: "隐藏灵动岛后系统会改在菜单栏显示小图标（AXVisualSupportAgent）；开启后将其一并隐藏",
                p: p
            ) {
                Toggle("", isOn: protectionMenuIconBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(p.primary)
            }

            if !protectionIndicator.statusMessage.isEmpty {
                Text(protectionIndicator.statusMessage)
                    .font(MD3Typography.caption)
                    .foregroundStyle(protectionIndicator.needsUniversalAccessGrant || protectionIndicator.needsControlCenterGrant ? Color.orange : p.onSurfaceMuted)
            }

            HStack(spacing: 8) {
                Button("授权灵动岛设置") { protectionIndicator.grantUniversalAccessFileAccess() }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .controlSize(.small)
                Button("授权菜单栏文件夹") { protectionIndicator.grantControlCenterAccess() }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .controlSize(.small)
                Button("完全磁盘访问…") { protectionIndicator.openFullDiskAccessSettings() }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .controlSize(.small)
                Button("应用并刷新") { protectionIndicator.applyFromUser() }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .controlSize(.small)
            }

            if !protectionIndicator.clients.isEmpty {
                MD3Divider()

                Text("保护覆盖应用（\(protectionIndicator.clients.count) 个）")
                    .font(MD3Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(p.onSurfaceMuted)

                ForEach(protectionIndicator.clients) { row in
                    HStack(spacing: 10) {
                        if let icon = row.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(row.name)
                                    .font(MD3Typography.rowTitle)
                                    .foregroundStyle(p.onSurface)
                                if row.isActive {
                                    Text("活跃")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(p.primary)
                                }
                            }
                            Text(row.detail)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(p.onSurfaceMuted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { row.isHidden },
                                set: { protectionIndicator.setClientHidden(row.id, hidden: $0) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .onAppear { protectionIndicator.refreshClients() }
    }

    private func automationContent(_ p: MD3Palette) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "指定 Wi-Fi 自动静音输出设备", p: p) {
                MD3SettingsRow(
                    title: "启用 Wi-Fi 自动静音",
                    subtitle: "切换 Wi-Fi 时触发，只对下方勾选的输出设备生效；不勾选的设备完全不受影响",
                    p: p
                ) {
                    Toggle("", isOn: wifiMuteEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("当前 Wi-Fi：\(wifiSpeaker.currentSSID ?? (store.data.resolvedWifiSpeakerMuteEnabled ? "未获取到" : "未启用自动静音"))")
                                .font(MD3Typography.rowTitle)
                                .foregroundStyle(p.onSurface)
                            Text("定位权限：\(wifiSpeaker.locationAuthorized ? "已授权" : (wifiSpeaker.locationDenied ? "已拒绝（需在系统设置中开启）" : "未授权（macOS 读取 SSID 必需）")) · 系统定位服务：\(wifiSpeaker.locationServicesEnabled ? "已开启" : "已关闭")")
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.onSurfaceMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if !wifiSpeaker.locationAuthorized {
                            Button(wifiSpeaker.locationDenied ? "打开定位设置" : "授权定位") {
                                wifiSpeaker.ensureLocationPermission()
                            }
                            .buttonStyle(MD3FilledButtonStyle())
                        }
                    }

                    MD3Divider()

                    HStack {
                        Text("受控输出设备（可多选，默认仅内建扬声器）")
                            .font(MD3Typography.rowTitle)
                            .foregroundStyle(p.onSurface)
                        Spacer()
                        Button("恢复默认（仅内建）") {
                            store.data.wifiTargetDeviceUIDs = nil
                            wifiSpeaker.refreshAvailableDevices()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())
                    }

                    if wifiSpeaker.availableDevices.isEmpty {
                        Text("未检测到可用的音频输出设备")
                            .font(.system(size: 12))
                            .foregroundStyle(p.onSurfaceMuted)
                    } else {
                        ForEach(wifiSpeaker.availableDevices) { device in
                            Toggle(isOn: Binding(
                                get: { wifiSpeaker.selectedDeviceUIDs(in: store.data).contains(device.uid) },
                                set: { checked in
                                    var current = wifiSpeaker.selectedDeviceUIDs(in: store.data)
                                    if checked {
                                        if !current.contains(device.uid) { current.append(device.uid) }
                                    } else {
                                        current.removeAll { $0 == device.uid }
                                    }
                                    store.data.wifiTargetDeviceUIDs = current
                                }
                            )) {
                                HStack(spacing: 6) {
                                    Text(device.name)
                                        .font(.system(size: 12.5))
                                    Text(device.isBuiltIn ? "内建" : "外接/其他")
                                        .font(.system(size: 10))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(device.isBuiltIn ? p.primaryContainer : p.surfaceContainer))
                                        .foregroundStyle(device.isBuiltIn ? p.onPrimaryContainer : p.onSurfaceVariant)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .foregroundStyle(p.onSurface)
                        }
                    }

                    MD3Divider()

                    ssidRuleEditor(
                        title: "静音网络 SSID",
                        subtitle: "连入列表中的任一 Wi-Fi 时自动静音勾选设备；可从附近网络选择或手动输入",
                        emptyHint: "暂未添加静音网络，不会在任何 Wi-Fi 下自动静音",
                        placeholder: "输入 SSID，或点「附近网络」选择",
                        ssids: AppSettingsData.parseSSIDList(store.data.wifiMuteSSIDs ?? ""),
                        input: $newMuteSSID,
                        onAdd: {
                            addSSIDs(from: newMuteSSID, existing: store.data.wifiMuteSSIDs ?? "") {
                                store.data.wifiMuteSSIDs = $0
                            }
                            newMuteSSID = ""
                        },
                        onRemove: { target in
                            removeSSID(target, from: store.data.wifiMuteSSIDs ?? "") {
                                store.data.wifiMuteSSIDs = $0
                            }
                        },
                        p: p
                    )

                    MD3Divider()

                    ssidRuleEditor(
                        title: "取消静音网络 SSID",
                        subtitle: "连入列表中的任一 Wi-Fi 时取消静音；不添加则不会自动取消静音",
                        emptyHint: "暂未添加取消静音网络（不会自动取消静音）",
                        placeholder: "输入 SSID，或点「附近网络」选择",
                        ssids: AppSettingsData.parseSSIDList(store.data.wifiUnmuteSSIDs ?? ""),
                        input: $newUnmuteSSID,
                        onAdd: {
                            addSSIDs(from: newUnmuteSSID, existing: store.data.wifiUnmuteSSIDs ?? "") {
                                store.data.wifiUnmuteSSIDs = $0
                            }
                            newUnmuteSSID = ""
                        },
                        onRemove: { target in
                            removeSSID(target, from: store.data.wifiUnmuteSSIDs ?? "") {
                                store.data.wifiUnmuteSSIDs = $0
                            }
                        },
                        p: p
                    )

                    MD3SettingsRow(title: "取消静音时恢复音量", subtitle: "0% 表示只取消静音、保持当前音量不变", p: p) {
                        HStack(spacing: 8) {
                            Slider(
                                value: Binding(
                                    get: { Double(store.data.resolvedWifiRestoreVolume) },
                                    set: { store.data.wifiRestoreVolume = Int($0.rounded()) }
                                ),
                                in: 0...100,
                                step: 5
                            )
                            .frame(width: 130)
                            Text("\(store.data.resolvedWifiRestoreVolume)%")
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(width: 38, alignment: .trailing)
                        }
                    }

                    HStack(spacing: 8) {
                        Button("按当前 Wi-Fi 应用一次") {
                            wifiSpeaker.applyCurrentNetworkRuleNow()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())

                        Button("测试静音勾选设备") {
                            _ = wifiSpeaker.muteSelectedDevices()
                            wifiSpeaker.logCurrentState()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())

                        Button("测试取消静音") {
                            _ = wifiSpeaker.unmuteSelectedDevices(restoreVolume: store.data.resolvedWifiRestoreVolume)
                            wifiSpeaker.logCurrentState()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())

                        Spacer()
                    }

                    if !wifiSpeaker.lastActionDescription.isEmpty {
                        Text(wifiSpeaker.lastActionDescription)
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.success)
                    }
                }
            }

            MD3SettingsCard(title: "耳机 / AirPods 自动音量", p: p) {
                MD3SettingsRow(
                    title: "连接指定耳机时自动调音量",
                    subtitle: "当系统默认输出切换为名称包含关键词的设备时，自动设置其输出音量",
                    p: p
                ) {
                    Toggle("", isOn: headsetVolumeEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                MD3SettingsRow(title: "设备名称关键词", subtitle: "默认输出设备名称包含该关键词时触发（不区分大小写）", p: p) {
                    TextField("如 Celeus AirPods", text: Binding(
                        get: { store.data.audioDeviceVolumeKeyword ?? "Celeus AirPods" },
                        set: { store.data.audioDeviceVolumeKeyword = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                }

                MD3SettingsRow(title: "目标音量", subtitle: "耳机连接时自动设定的音量百分比", p: p) {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { Double(store.data.resolvedAudioDeviceVolumeLevel) },
                                set: { store.data.audioDeviceVolumeLevel = Int($0.rounded()) }
                            ),
                            in: 0...100,
                            step: 5
                        )
                        .frame(width: 130)
                        Text("\(store.data.resolvedAudioDeviceVolumeLevel)%")
                            .font(.system(size: 11.5, design: .monospaced))
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }

            protectionIndicatorCard(p)
        }
        .onAppear {
            if wifiSpeaker.nearbySSIDs.isEmpty {
                wifiSpeaker.scanNearbySSIDs()
            }
        }
    }

    private func inputSourceContent(_ p: MD3Palette) -> some View {
        let sources = inputSourceManager.availableSources
        let defaultOptions = [MD3DropdownOption("", title: "不切换（保持当前输入法）")]
            + sources.map { MD3DropdownOption($0.id, title: $0.name) }
        let sortedRules = store.data.resolvedInputSourceRules.sorted {
            InputSourceManager.appName(for: $0.key)
                .localizedStandardCompare(InputSourceManager.appName(for: $1.key)) == .orderedAscending
        }

        var seenBundleIDs = Set<String>()
        let installedAppOptions: [MD3DropdownOption<String>] = [MD3DropdownOption("", title: "选择应用…")] + appSearch.apps
            .compactMap { entry -> MD3DropdownOption<String>? in
                let bundleID = entry.bundleID
                guard !bundleID.isEmpty,
                      bundleID != Bundle.main.bundleIdentifier,
                      store.data.resolvedInputSourceRules[bundleID] == nil,
                      seenBundleIDs.insert(bundleID).inserted else {
                    return nil
                }
                return MD3DropdownOption(bundleID, title: entry.displayName)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        let addSourceOptions = [MD3DropdownOption("", title: "选择输入法…")]
            + sources.map { MD3DropdownOption($0.id, title: $0.name) }

        return VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "按应用自动切换输入法", p: p) {
                MD3SettingsRow(
                    title: "启用自动切换",
                    subtitle: "切换前台应用时静默切换至指定输入法，不显示浮窗提示",
                    p: p
                ) {
                    Toggle("", isOn: inputSourceEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                MD3SettingsRow(
                    title: "其他应用默认使用",
                    subtitle: "未单独配置规则的应用将统一切换到此输入法",
                    p: p
                ) {
                    MD3Dropdown(
                        selection: defaultInputSourceBinding,
                        options: defaultOptions,
                        width: 220
                    )
                }
            }

            MD3SettingsCard(title: "已设置的应用规则（\(sortedRules.count) 个）", p: p) {
                MD3AdaptiveRow {
                    MD3Dropdown(
                        selection: $selectedAppToAddRule,
                        options: installedAppOptions,
                        width: 185,
                        searchPrompt: "搜索应用"
                    )

                    MD3Dropdown(
                        selection: $selectedSourceToAddRule,
                        options: addSourceOptions,
                        width: 175
                    )
                } actions: {
                    Button("添加") {
                        guard !selectedAppToAddRule.isEmpty, !selectedSourceToAddRule.isEmpty else { return }
                        inputSourceManager.setRule(
                            bundleID: selectedAppToAddRule,
                            sourceID: selectedSourceToAddRule,
                            applyIfCurrent: true
                        )
                        selectedAppToAddRule = ""
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                    .disabled(selectedAppToAddRule.isEmpty || selectedSourceToAddRule.isEmpty)

                    Button {
                        inputSourceManager.refreshAvailableSources()
                        appSearch.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())
                    .help("刷新系统输入法与应用列表")
                }

                if sortedRules.isEmpty {
                    MD3Divider()
                    Text("暂无单独规则。也可以在顶部菜单栏点击 InvokeCat 图标，直接为当前前台应用一键指定输入法。")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceMuted)
                        .padding(.vertical, 4)
                } else {
                    MD3Divider()
                    VStack(spacing: 0) {
                        ForEach(Array(sortedRules.enumerated()), id: \.element.key) { idx, entry in
                            let bundleID = entry.key
                            let sourceID = entry.value
                            HStack(spacing: 10) {
                                if let icon = InputSourceManager.appIcon(for: bundleID, size: 22) {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 22, height: 22)
                                } else {
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(p.onSurfaceMuted)
                                        .frame(width: 22, height: 22)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(InputSourceManager.appName(for: bundleID))
                                        .font(MD3Typography.rowTitle)
                                        .foregroundStyle(p.onSurface)
                                        .lineLimit(1)
                                    Text(bundleID)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(p.onSurfaceMuted)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                MD3Dropdown(
                                    selection: Binding(
                                        get: { sourceID },
                                        set: { newID in
                                            inputSourceManager.setRule(bundleID: bundleID, sourceID: newID, applyIfCurrent: true)
                                        }
                                    ),
                                    options: sources.map { MD3DropdownOption($0.id, title: $0.name) },
                                    width: 170
                                )

                                Button(role: .destructive) {
                                    inputSourceManager.setRule(bundleID: bundleID, sourceID: nil, applyIfCurrent: true)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(MD3Typography.supporting)
                                        .foregroundStyle(p.onSurfaceMuted)
                                        .frame(width: 26, height: 26)
                                }
                                .buttonStyle(.plain)
                                .help("删除规则")
                            }
                            .padding(.vertical, 5)

                            if idx < sortedRules.count - 1 {
                                MD3Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Clean Mode Content

    private func cleanModeContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "快速进入", p: p) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(p.primaryContainer)
                            .frame(width: 38, height: 38)
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(p.onPrimaryContainer)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("锁定键盘与媒体键，并全屏黑屏")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(p.onSurface)
                        Text("方便安心擦拭键盘与屏幕，不会误触任何按键；移动鼠标即可显示“退出清洁模式”按钮。")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.onSurfaceMuted)
                    }

                    Spacer()

                    Button("进入清洁模式") {
                        CleanModeController.shared.enter()
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                }
            }

            MD3SettingsCard(title: "快捷入口", p: p) {
                MD3SettingsRow(
                    title: "顶部菜单栏",
                    subtitle: "点击菜单栏 InvokeCat 图标，选择独立的“清洁模式（锁屏与键盘）”菜单项",
                    p: p
                ) {
                    MD3ChipBadge(text: "菜单栏")
                }

                MD3Divider()

                MD3SettingsRow(
                    title: "主启动器搜索",
                    subtitle: "呼出启动器后输入“清洁模式”、“qj”或“clean”，按回车直接进入",
                    p: p
                ) {
                    MD3ChipBadge(text: store.data.launcherHotKey.displayString)
                }
            }

            MD3SettingsCard(title: "权限与退出说明", p: p) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isAXTrusted ? p.successContainer : p.surfaceContainer)
                            .frame(width: 34, height: 34)
                        Image(systemName: isAXTrusted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(isAXTrusted ? p.success : p.warning)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isAXTrusted ? "辅助功能权限已就绪，可正常锁定键盘" : "需要辅助功能权限以锁定键盘输入")
                            .font(MD3Typography.rowTitle)
                            .foregroundStyle(p.onSurface)
                        Text("进入清洁模式后会拦截全部键盘、快捷键与多媒体键输入；移动鼠标后点击浮现的“退出清洁模式”按钮即可恢复。")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceMuted)
                    }

                    Spacer()

                    if !isAXTrusted {
                        Button("前往授权") {
                            AccessibilityHelper.requestPermissionPrompt()
                            AccessibilityHelper.openAccessibilitySettings()
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: - Encrypted Snippets Content

    private func snippetsContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "本地加密存储", p: p) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(p.success)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AES-256-GCM 本机硬件绑定加密")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.onSurface)
                        Text("条目以密文保存于本地（0600 权限），无需每次验证即可在启动器中直接搜索；粘贴时自动隐藏并不写入剪切板历史。")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceMuted)
                    }
                    Spacer()
                }
            }

            MD3SettingsCard(title: "添加加密常用词 / 备忘", p: p) {
                HStack(spacing: 8) {
                    TextField("标题（如：招行储蓄卡 / OpenAI API Key）", text: $newSnippetTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    TextField("标签（可选）", text: $newSnippetKeyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(width: 110, height: 32)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextEditor(text: $newSnippetContent)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 64)
                    .padding(8)
                    .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack {
                    Toggle("敏感内容默认遮罩隐藏", isOn: $newSnippetSensitive)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                    Spacer()
                    Button("加密保存") {
                        let content = newSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !content.isEmpty else { return }
                        snippetStore.add(
                            title: newSnippetTitle,
                            keyword: newSnippetKeyword,
                            content: newSnippetContent,
                            isSensitive: newSnippetSensitive
                        )
                        newSnippetTitle = ""
                        newSnippetKeyword = ""
                        newSnippetContent = ""
                        newSnippetSensitive = true
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                    .disabled(newSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            MD3SettingsCard(title: "已加密保存（\(snippetStore.items.count) 条）", p: p) {
                if snippetStore.items.isEmpty {
                    Text("暂无条目。添加后可直接在启动器搜索标题或标签回车输入，或通过菜单栏 / 启动器列表进入管理。")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceMuted)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(snippetStore.items.enumerated()), id: \.element.id) { idx, item in
                            settingsSnippetRow(item: item, p: p)
                            if idx < snippetStore.items.count - 1 {
                                MD3Divider()
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                }
            }
        }
    }

    private func startEditingSettingsSnippet(_ item: SnippetItem) {
        editingSettingsSnippetID = item.id
        editSnippetTitle = item.title
        editSnippetKeyword = item.keyword
        editSnippetContent = item.content
        editSnippetSensitive = item.isSensitive
        editSnippetPinned = item.isPinned
    }

    private func saveEditingSettingsSnippet(_ original: SnippetItem) {
        let trimmed = editSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = original
        updated.title = editSnippetTitle
        updated.keyword = editSnippetKeyword
        updated.content = editSnippetContent
        updated.isSensitive = editSnippetSensitive
        updated.isPinned = editSnippetPinned
        snippetStore.update(updated)
        if editSnippetSensitive {
            revealedSettingsSnippetIDs.remove(original.id)
        }
        editingSettingsSnippetID = nil
    }

    @ViewBuilder
    private func settingsSnippetRow(item: SnippetItem, p: MD3Palette) -> some View {
        if editingSettingsSnippetID == item.id {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("编辑常用词")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(p.primary)
                    Spacer()
                    Toggle("遮罩隐藏", isOn: $editSnippetSensitive)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(p.primary)
                    Toggle("置顶", isOn: $editSnippetPinned)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(p.primary)
                }

                HStack(spacing: 8) {
                    TextField("标题（如：招行储蓄卡 / OpenAI API Key）", text: $editSnippetTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    TextField("标签（可选）", text: $editSnippetKeyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 10)
                        .frame(width: 110, height: 30)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextEditor(text: $editSnippetContent)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 76)
                    .padding(8)
                    .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack(spacing: 8) {
                    Spacer()
                    Button("取消") {
                        editingSettingsSnippetID = nil
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    Button("保存修改") {
                        saveEditingSettingsSnippet(item)
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                    .disabled(editSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(12)
            .background(p.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(p.primary.opacity(0.35), lineWidth: 1)
            )
        } else {
            let revealed = !item.isSensitive || revealedSettingsSnippetIDs.contains(item.id)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(p.primary)
                        }
                        Text(item.displayTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(p.onSurface)
                            .lineLimit(1)
                        if !item.keyword.isEmpty {
                            MD3ChipBadge(text: item.keyword)
                        }
                        Button {
                            snippetStore.toggleSensitive(item)
                            if !item.isSensitive {
                                revealedSettingsSnippetIDs.remove(item.id)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: item.isSensitive ? "eye.slash" : "eye")
                                    .font(.system(size: 8.5, weight: .semibold))
                                Text(item.isSensitive ? "已遮罩" : "明文")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(item.isSensitive ? p.onPrimaryContainer : p.onSurfaceVariant)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                item.isSensitive ? p.primaryContainer : p.surfaceContainer,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .help(item.isSensitive ? "点击取消遮罩（改为明文显示）" : "点击开启遮罩隐藏")
                    }
                    Text(revealed ? item.singleLineContent : item.maskedPreview)
                        .font(.system(size: 11, design: item.isSensitive ? .monospaced : .default))
                        .foregroundStyle(p.onSurfaceMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 6)

                if item.isSensitive {
                    Button {
                        if revealedSettingsSnippetIDs.contains(item.id) {
                            revealedSettingsSnippetIDs.remove(item.id)
                        } else {
                            revealedSettingsSnippetIDs.insert(item.id)
                        }
                    } label: {
                        Image(systemName: revealed ? "eye.slash" : "eye")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(revealed ? "隐藏明文" : "临时查看明文")
                }

                Button {
                    startEditingSettingsSnippet(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("编辑常用词")

                Button {
                    ClipboardManager.shared.copyConcealedText(item.content, autoClearAfter: 15)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceVariant)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("安全复制（不留剪切板记录）")

                Button {
                    snippetStore.togglePin(item)
                } label: {
                    Image(systemName: item.isPinned ? "pin.slash" : "pin")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(item.isPinned ? p.primary : p.onSurfaceVariant)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "取消置顶" : "置顶")

                Button(role: .destructive) {
                    if editingSettingsSnippetID == item.id {
                        editingSettingsSnippetID = nil
                    }
                    snippetStore.delete(item)
                } label: {
                    Image(systemName: "trash")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceMuted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("删除")
            }
        }
    }

    // MARK: - Selection Content

    private func selectionContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "划词触发方式", p: p) {
                MD3SettingsRow(title: "启用划词功能", p: p) {
                    Toggle("", isOn: $store.data.selectionEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                        .onChange(of: store.data.selectionEnabled) { _, _ in
                            onHotKeysChanged()
                        }
                }

                MD3Divider()

                MD3SettingsRow(title: "触发方式", p: p) {
                    MD3Dropdown(
                        selection: triggerModeBinding,
                        options: SelectionTriggerMode.allCases.map { MD3DropdownOption($0, title: $0.title) },
                        width: 248
                    )
                }

                if store.data.resolvedTriggerMode == .mouseButtonLongPress {
                    MD3Divider()

                    MD3SettingsRow(title: "触发鼠标按键", subtitle: "选中文本后长按该按键直接弹出浮窗", p: p) {
                        MD3Dropdown(
                            selection: mouseButtonBinding,
                            options: SelectionMouseButton.allCases.map { MD3DropdownOption($0, title: $0.title) },
                            width: 218
                        )
                    }

                    MD3Divider()

                    MD3SettingsRow(title: "长按判定时长", subtitle: "短按保留浏览器前进/后退或中键原功能", p: p) {
                        MD3Dropdown(
                            selection: longPressMsBinding,
                            options: [
                                MD3DropdownOption(200, title: "200 ms（极快）"),
                                MD3DropdownOption(300, title: "300 ms（推荐）"),
                                MD3DropdownOption(450, title: "450 ms（防误触）"),
                                MD3DropdownOption(600, title: "600 ms（长按）")
                            ],
                            width: 165
                        )
                    }
                }

                if store.data.resolvedTriggerMode == .hotKey {
                    MD3Divider()

                    MD3SettingsRow(title: "划词触发快捷键", subtitle: "选中文本后按下立即弹出浮窗", p: p) {
                        Button("\(store.data.resolvedSelectionHotKey.displayString) · 前往快捷键") {
                            selectedTab = .shortcuts
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())
                    }
                }

                if store.data.resolvedTriggerMode == .hoverIcon || store.data.resolvedTriggerMode == .clickIcon {
                    MD3Divider()

                    MD3SettingsRow(title: "同语言文本也显示悬浮图标", subtitle: "关闭时仅在选中外语或可解码密文时弹出；开启后中文也可展开快捷菜单（AI 总结 / 编解码）", p: p) {
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { store.data.resolvedSelectionAllowSameLanguage },
                                set: { store.data.selectionAllowSameLanguage = $0 }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                    }
                }

                MD3Divider()

                MD3SettingsRow(title: "启用 ⌘C 兼容回退", subtitle: "适配 Chrome / VS Code 等应用并自动还原原剪切板", p: p) {
                    Toggle("", isOn: $store.data.selectionUseCmdCFallback)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }
            }

            MD3SettingsCard(title: "禁用应用列表", p: p) {
                if store.data.excludedBundleIDs.isEmpty {
                    Text("暂无禁用应用，点击下方按钮添加")
                        .font(.system(size: 12))
                        .foregroundStyle(p.onSurfaceMuted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.data.excludedBundleIDs.enumerated()), id: \.element) { idx, bundleID in
                            excludedAppRow(bundleID: bundleID, p: p)
                            if idx < store.data.excludedBundleIDs.count - 1 {
                                MD3Divider()
                            }
                        }
                    }
                }

                MD3Divider()

                HStack(spacing: 8) {
                    let availableApps = appSearch.apps.filter {
                        !$0.bundleID.isEmpty && !store.data.excludedBundleIDs.contains($0.bundleID)
                    }
                    MD3ActionMenuButton(
                        title: "从已安装应用添加",
                        systemImage: "plus",
                        menuMinWidth: 230,
                        items: availableApps.map { app in
                            MD3ActionMenuItem(title: app.displayName, subtitle: app.bundleID) {
                                addExcludedBundleID(app.bundleID)
                            }
                        }
                    )

                    Button("浏览 .app…") {
                        pickApplicationToExclude()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    Spacer()
                }

                HStack(spacing: 8) {
                    TextField("或输入 Bundle ID（如 com.apple.Terminal）", text: $newExcludedBundleID)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button("添加") {
                        addExcludedBundleID(newExcludedBundleID)
                        newExcludedBundleID = ""
                    }
                    .buttonStyle(MD3TonalButtonStyle())
                    .disabled(newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    // MARK: - Translation Content

    private func translationContent(_ p: MD3Palette) -> some View {
        let orderedChannels = store.data.orderedTranslationChannels
        let primaryEnabledID = store.data.enabledTranslationChannelsInPriorityOrder.first?.id

        return VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "划词翻译优先级（划词默认仅启用第 1 个已开启渠道，浮窗内可按 Tab 临时切换）", p: p) {
                VStack(spacing: 0) {
                    ForEach(Array(orderedChannels.enumerated()), id: \.element.id) { idx, ch in
                        HStack(spacing: 10) {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(ch.id == primaryEnabledID ? p.onPrimaryContainer : p.onSurfaceMuted)
                                .frame(width: 22, height: 22)
                                .background(
                                    Circle()
                                        .fill(ch.id == primaryEnabledID ? p.primaryContainer : p.surfaceContainer)
                                )

                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 6) {
                                    Text(ch.name)
                                        .font(MD3Typography.rowTitle)
                                        .foregroundStyle(ch.isEnabled ? p.onSurface : p.onSurfaceMuted)

                                    if ch.id == primaryEnabledID {
                                        MD3ChipBadge(text: "划词默认", highlighted: true)
                                    } else if !ch.isEnabled {
                                        MD3ChipBadge(text: "已关闭")
                                    }
                                }
                                Text(ch.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(p.onSurfaceMuted)
                            }

                            Spacer()

                            HStack(spacing: 4) {
                                Button {
                                    store.data.moveTranslationChannel(id: ch.id, delta: -1)
                                } label: {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(idx == 0 ? p.onSurfaceMuted.opacity(0.35) : p.onSurfaceVariant)
                                        .frame(width: 24, height: 24)
                                        .background(p.surfaceContainer, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(idx == 0)
                                .help("提高优先级")

                                Button {
                                    store.data.moveTranslationChannel(id: ch.id, delta: 1)
                                } label: {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(idx == orderedChannels.count - 1 ? p.onSurfaceMuted.opacity(0.35) : p.onSurfaceVariant)
                                        .frame(width: 24, height: 24)
                                        .background(p.surfaceContainer, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(idx == orderedChannels.count - 1)
                                .help("降低优先级")
                            }
                        }
                        .padding(.vertical, 5)

                        if idx < orderedChannels.count - 1 {
                            MD3Divider()
                        }
                    }
                }
            }

            MD3SettingsCard(title: "内置与免 Key 渠道", p: p) {
                MD3SettingsRow(title: "macOS 系统词典", subtitle: "单词或短语离线瞬时查词", p: p) {
                    Toggle("", isOn: $store.data.dictionaryEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                MD3SettingsRow(title: "Bilibili 翻译（Index-Translate）", subtitle: "免费免 Key 流式翻译，同时支持剪切板图片直译", p: p) {
                    Toggle("", isOn: bilibiliEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                if store.data.resolvedBilibiliEnabled {
                    MD3Divider()
                    MD3SettingsRow(title: "Bilibili 模型", p: p) {
                        MD3Dropdown(
                            selection: bilibiliModelBinding,
                            options: BilibiliTranslateModel.allCases.map { MD3DropdownOption($0, title: $0.title) },
                            width: 248
                        )
                    }
                }

                MD3Divider()

                MD3SettingsRow(title: "Google 翻译", subtitle: "默认免 Key 可用，含词性释义", p: p) {
                    Toggle("", isOn: $store.data.googleEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                if store.data.googleEnabled {
                    MD3Divider()
                    md3LabeledInput("Google Cloud 官方 API Key（可选，留空走免费接口）", p: p) {
                        SecureField("AIza...", text: $store.data.googleOfficialAPIKey)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }

            MD3SettingsCard(title: "自定义大模型翻译渠道（支持添加多个 · API Key 可留空）", p: p) {
                let channels = store.data.resolvedLLMChannels
                if channels.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15))
                            .foregroundStyle(p.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("暂未添加大模型翻译渠道")
                                .font(MD3Typography.rowTitle)
                                .foregroundStyle(p.onSurface)
                            Text("默认不启用大模型；添加并开启后将长期保留，支持 OpenAI / DeepSeek / Ollama / 自建网关等，API Key 可为空。")
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                    }
                    .padding(.vertical, 2)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(channels.enumerated()), id: \.element.id) { idx, channel in
                            llmChannelRow(channel: channel, p: p)
                            if idx < channels.count - 1 {
                                MD3Divider()
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                }

                MD3Divider()

                HStack(spacing: 8) {
                    MD3ActionMenuButton(
                        title: "添加大模型渠道",
                        systemImage: "plus",
                        menuMinWidth: 240,
                        items: [
                            MD3ActionMenuItem(title: "OpenAI", subtitle: "gpt-4o-mini", icon: "sparkles") {
                                addLLMChannel(name: "OpenAI", baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini")
                            },
                            MD3ActionMenuItem(title: "DeepSeek", subtitle: "deepseek-chat", icon: "sparkles") {
                                addLLMChannel(name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat")
                            },
                            MD3ActionMenuItem(title: "OpenRouter", subtitle: "openai/gpt-4o-mini", icon: "globe") {
                                addLLMChannel(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "openai/gpt-4o-mini")
                            },
                            MD3ActionMenuItem(title: "Ollama 本地", subtitle: "qwen2.5:7b · 免 Key", icon: "desktopcomputer") {
                                addLLMChannel(name: "Ollama 本地", baseURL: "http://localhost:11434/v1", model: "qwen2.5:7b")
                            },
                            MD3ActionMenuItem(title: "自定义 OpenAI 兼容接口…", subtitle: "手动填写 Base URL 与模型", icon: "slider.horizontal.3", dividerBefore: true) {
                                addLLMChannel(name: "自定义模型 \(channels.count + 1)", baseURL: "http://localhost:11434/v1", model: "")
                            }
                        ]
                    )

                    Spacer()

                    if !channels.isEmpty {
                        MD3ChipBadge(text: "已启用 \(store.data.activeLLMChannels.count) / \(channels.count)")
                    }
                }
            }
        }
    }

    private func llmChannelRow(channel: LLMChannelConfig, p: MD3Palette) -> some View {
        let isExpanded = expandedChannelID == channel.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        expandedChannelID = isExpanded ? nil : channel.id
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(p.onSurfaceMuted)
                            .frame(width: 14)

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(channel.name.isEmpty ? "未命名渠道" : channel.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(p.onSurface)
                            Text("\(channel.model.isEmpty ? "未填写模型" : channel.model) · \(channel.baseURL)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(p.onSurfaceMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                Toggle("", isOn: channelBinding(for: channel.id, keyPath: \.isEnabled))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(p.primary)

                Button(role: .destructive) {
                    deleteLLMChannel(id: channel.id)
                } label: {
                    Image(systemName: "trash")
                        .font(MD3Typography.supporting)
                        .foregroundStyle(p.onSurfaceMuted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("删除渠道")
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    md3LabeledInput("渠道名称", p: p) {
                        TextField("例如 DeepSeek / 本地 Ollama", text: channelBinding(for: channel.id, keyPath: \.name))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    md3LabeledInput("Base URL", p: p) {
                        TextField("https://api.openai.com/v1", text: channelBinding(for: channel.id, keyPath: \.baseURL))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    md3LabeledInput("API Key（允许为空）", p: p) {
                        SecureField("可留空（如本地 Ollama / 无鉴权网关）", text: channelBinding(for: channel.id, keyPath: \.apiKey))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    md3LabeledInput("Model 名称", p: p) {
                        TextField("例如 gpt-4o-mini / qwen2.5:7b", text: channelBinding(for: channel.id, keyPath: \.model))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    md3LabeledInput("System Prompt", p: p) {
                        TextEditor(text: channelBinding(for: channel.id, keyPath: \.systemPrompt))
                            .font(MD3Typography.supporting)
                            .scrollContentBackground(.hidden)
                            .frame(height: 54)
                            .padding(8)
                            .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    HStack(spacing: 8) {
                        Button(testingChannelID == channel.id ? "测试中…" : "测试连接") {
                            runLLMTest(for: channel)
                        }
                        .buttonStyle(MD3TonalButtonStyle())
                        .disabled(testingChannelID == channel.id || channel.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || channel.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if let status = channelTestResults[channel.id] {
                            Text(status)
                                .font(MD3Typography.caption)
                                .foregroundStyle(status.hasPrefix("✓") ? p.success : p.error)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                }
                .padding(.leading, 18)
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Clipboard Content

    private var clipboardMaxItemsBinding: Binding<Int> {
        Binding(
            get: {
                let value = store.data.clipboardMaxItems
                return value <= 0 ? AppSettingsData.clipboardMaxItemsUnlimited : value
            },
            set: { newValue in
                store.data.clipboardMaxItems = newValue
                clipboardManager.applyRetentionPolicy()
            }
        )
    }

    private var clipboardRetentionPeriodBinding: Binding<ClipboardRetentionPeriod> {
        Binding(
            get: { store.data.resolvedClipboardRetentionPeriod },
            set: { newValue in
                store.data.clipboardRetentionPeriod = newValue
                clipboardManager.applyRetentionPolicy()
            }
        )
    }

    private var clipboardMaxItemsOptions: [MD3DropdownOption<Int>] {
        var values = [50, 100, 200, 500, 1000]
        let current = store.data.clipboardMaxItems
        if current > 0 && !values.contains(current) {
            values.append(current)
            values.sort()
        }
        var options = values.map { MD3DropdownOption($0, title: "\($0) 条") }
        options.append(MD3DropdownOption(AppSettingsData.clipboardMaxItemsUnlimited, title: "不限制"))
        return options
    }

    private func clipboardContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            MD3SettingsCard(title: "记录与粘贴", p: p) {
                MD3SettingsRow(title: "后台记录剪切板历史", subtitle: "支持文本、图片与文件", p: p) {
                    Toggle("", isOn: $store.data.clipboardEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                MD3SettingsRow(title: "按 ↩ 自动粘贴到活动应用", subtitle: "关闭后仅复制到系统剪切板", p: p) {
                    Toggle("", isOn: $store.data.clipboardAutoPaste)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                MD3SettingsRow(
                    title: "最大保留条数",
                    subtitle: "超出后自动清理最早的未置顶记录；设为“不限制”时仅按保留时间或手动清理",
                    p: p
                ) {
                    MD3Dropdown(
                        selection: clipboardMaxItemsBinding,
                        options: clipboardMaxItemsOptions,
                        width: 124
                    )
                }

                MD3Divider()

                MD3SettingsRow(
                    title: "保留时间",
                    subtitle: "超过设定时间后自动清理未置顶记录，置顶记录不受影响",
                    p: p
                ) {
                    MD3Dropdown(
                        selection: clipboardRetentionPeriodBinding,
                        options: ClipboardRetentionPeriod.allCases.map {
                            MD3DropdownOption($0, title: $0.title)
                        },
                        width: 124
                    )
                }
            }

            MD3SettingsCard(title: "存储管理", p: p) {
                HStack(spacing: 8) {
                    Text("已保存 \(clipboardManager.items.count) 条记录")
                        .font(.system(size: 12))
                        .foregroundStyle(p.onSurfaceVariant)
                    Spacer()
                    Button("清空未置顶") {
                        clipboardManager.clearUnpinned()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    Button("清空全部") { confirmingClearHistory = true }
                        .buttonStyle(MD3FilledButtonStyle(isDestructive: true))
                        .disabled(clipboardManager.items.isEmpty)
                        .alert("清空全部剪切板历史？", isPresented: $confirmingClearHistory) {
                            Button("取消", role: .cancel) {}
                            Button("清空全部", role: .destructive) { clipboardManager.clearAll() }
                        } message: {
                            Text("所有记录和图片都将被删除，包括置顶记录。此操作无法撤销。")
                        }
                }
            }
        }
    }

    // MARK: - Cloud Sync Content

    private var cloudSyncEnabledBinding: Binding<Bool> {
        Binding(
            get: { store.data.resolvedCloudSyncEnabled },
            set: { enabled in
                cloudSync.setEnabled(enabled)
            }
        )
    }

    private func cloudSyncContent(_ p: MD3Palette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Card 1: Status & Master Switch
            MD3SettingsCard(title: "同步状态", p: p) {
                MD3SettingsRow(
                    title: "启用文件夹云同步",
                    subtitle: "支持 iCloud Drive、坚果云、Dropbox、OneDrive 或 Syncthing 同步目录，无需苹果付费开发者账号",
                    p: p
                ) {
                    Toggle("", isOn: cloudSyncEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(p.primary)
                }

                MD3Divider()

                HStack(spacing: 10) {
                    syncStatusPill(p)

                    VStack(alignment: .leading, spacing: 2) {
                        if let syncedAt = cloudSync.lastSyncedAt {
                            Text("上次同步：\(Self.syncDateFormatter.string(from: syncedAt))")
                                .font(MD3Typography.control)
                                .foregroundStyle(p.onSurface)
                        } else {
                            Text(cloudSync.isEnabled ? "尚未完成首次同步" : "开启后将自动监听目录变更并在本地修改时增量同步")
                                .font(MD3Typography.control)
                                .foregroundStyle(p.onSurfaceVariant)
                        }

                        if !cloudSync.lastSummary.isEmpty {
                            Text(cloudSync.lastSummary)
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                    }

                    Spacer()

                    if cloudSync.currentFolderURL != nil {
                        Button("打开目录") {
                            cloudSync.openSyncFolderInFinder()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())
                    }

                    Button("立即同步") {
                        cloudSync.syncNow()
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                    .disabled(!cloudSync.isEnabled || cloudSync.currentFolderURL == nil || !cloudSync.hasSavedPassphrase || cloudSync.state == .syncing)
                }

                if case .error(let message) = cloudSync.state {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(p.error)
                            .padding(.top, 1)
                        Text(message)
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.error)
                            .textSelection(.enabled)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(p.error.opacity(0.10))
                    )
                }
            }

            // Card 2: Sync Folder Selection (iCloud Drive / Custom)
            MD3SettingsCard(title: "同步目录（仅保存于本机）", p: p) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: isCurrentFolderInICloudDrive ? "icloud.fill" : "folder.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(p.primary)

                        Text(cloudSync.currentFolderURL?.path ?? "尚未选择同步文件夹")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(cloudSync.currentFolderURL == nil ? p.onSurfaceMuted : p.onSurface)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)

                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(p.surfaceContainerLow)
                    )

                    HStack(spacing: 8) {
                        Button {
                            cloudSync.useDefaultICloudDriveFolder()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "icloud")
                                Text("使用 iCloud Drive 目录")
                            }
                        }
                        .buttonStyle(MD3TonalButtonStyle())
                        .disabled(!cloudSync.isICloudDriveAvailable)

                        Button("选择其他文件夹…") {
                            pickSyncFolder()
                        }
                        .buttonStyle(MD3OutlinedButtonStyle())

                        Spacer()

                        if !cloudSync.isICloudDriveAvailable {
                            Text("未检测到 iCloud Drive")
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.warning)
                        }
                    }

                    if cloudSync.hasExistingRemoteVault {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(MD3Typography.supporting)
                                .foregroundStyle(p.primary)
                            Text("检测到该目录中已存在加密云端数据（invokecat-sync.vault）。在新 Mac 上请输入相同的同步主密码解锁并自动合并。")
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.onSurfaceVariant)
                        }
                    } else if cloudSync.currentFolderURL != nil {
                        Text("同步文件将以密文形式保存为目录中的 invokecat-sync.vault（支持自动拉取 iCloud 占位文件并合并多端冲突副本）。")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceMuted)
                    }
                }
            }

            // Card 3: End-to-End Encryption Passphrase
            MD3SettingsCard(title: "端到端加密（E2EE）主密码", p: p) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: cloudSync.hasSavedPassphrase ? "key.fill" : "lock.open.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(cloudSync.hasSavedPassphrase ? p.success : p.warning)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(cloudSync.hasSavedPassphrase ? "同步主密码已安全保存于本机 macOS 钥匙串" : "请设置或输入同步主密码")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(p.onSurface)
                            Text("云端文件使用 PBKDF2-HMAC-SHA256（200,000 轮）+ AES-256-GCM 整包加密。网盘仅能看到密文，忘记主密码将无法恢复云端数据。")
                                .font(MD3Typography.caption)
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Group {
                            if showSyncPassphrase {
                                TextField("输入同步主密码（多台 Mac 保持一致）", text: $syncPassphraseInput)
                            } else {
                                SecureField("输入同步主密码（多台 Mac 保持一致）", text: $syncPassphraseInput)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(p.surfaceContainerLow)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(p.outlineVariant, lineWidth: 1)
                        )

                        Button {
                            showSyncPassphrase.toggle()
                        } label: {
                            Image(systemName: showSyncPassphrase ? "eye.slash" : "eye")
                                .font(.system(size: 12))
                                .foregroundStyle(p.onSurfaceVariant)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(p.surfaceContainer))
                        }
                        .buttonStyle(.plain)
                        .help(showSyncPassphrase ? "隐藏密码" : "显示密码")

                        Button("随机生成") {
                            syncPassphraseInput = CloudSyncCrypto.generateRecoveryPassphrase()
                            showSyncPassphrase = true
                        }
                        .buttonStyle(MD3TonalButtonStyle())

                        if !syncPassphraseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(copiedPassphraseFeedback ? "已复制" : "复制") {
                                copyPassphraseToPasteboard(syncPassphraseInput)
                            }
                            .buttonStyle(MD3OutlinedButtonStyle())
                        }
                    }

                    HStack(spacing: 8) {
                        Button(cloudSync.hasExistingRemoteVault ? "解锁并同步" : "保存密码并同步") {
                            let pass = syncPassphraseInput
                            cloudSync.savePassphraseAndSync(pass, enableSync: true)
                            syncPassphraseInput = ""
                            showSyncPassphrase = false
                        }
                        .buttonStyle(MD3FilledButtonStyle())
                        .disabled(syncPassphraseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if cloudSync.hasSavedPassphrase && !syncPassphraseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("更换云端加密密码") {
                                let newPass = syncPassphraseInput
                                cloudSync.rotatePassphrase(to: newPass)
                                syncPassphraseInput = ""
                                showSyncPassphrase = false
                            }
                            .buttonStyle(MD3OutlinedButtonStyle())
                        }

                        Spacer()

                        if cloudSync.hasSavedPassphrase {
                            Button("清除本机钥匙串密码") {
                                cloudSync.clearSavedPassphrase()
                            }
                            .buttonStyle(MD3OutlinedButtonStyle())
                        }
                    }
                }
            }

            // Card 4: Sync Scope Transparency
            MD3SettingsCard(title: "同步范围与隐私边界", p: p) {
                VStack(alignment: .leading, spacing: 8) {
                    syncScopeRow(
                        icon: "checkmark.circle.fill",
                        color: p.success,
                        title: "端到端加密同步（跨 Mac 自动合并）",
                        detail: "偏好设置、全局快捷键、外观主题、划词设置、翻译渠道与大模型 / Google API Key、加密常用词与备忘（按条目 ID + 内容自动判重合并，支持软删除同步）",
                        p: p
                    )

                    MD3Divider()

                    syncScopeRow(
                        icon: "nosign",
                        color: p.onSurfaceMuted,
                        title: "仅保留本机（绝不上传同步）",
                        detail: "按应用自动切换输入法规则、剪切板历史与图片、启动器应用使用频率、开机自启状态与本机同步目录路径",
                        p: p
                    )
                }
            }
        }
    }

    private var isCurrentFolderInICloudDrive: Bool {
        guard let path = cloudSync.currentFolderURL?.path else { return false }
        return path.contains("/Library/Mobile Documents/com~apple~CloudDocs")
    }

    private func syncStatusPill(_ p: MD3Palette) -> some View {
        let dotColor: Color
        let bgColor: Color
        switch cloudSync.state {
        case .disabled:
            dotColor = p.onSurfaceMuted
            bgColor = p.surfaceContainer
        case .needsConfiguration:
            dotColor = p.warning
            bgColor = p.surfaceContainer
        case .syncing:
            dotColor = p.primary
            bgColor = p.primaryContainer.opacity(0.65)
        case .synced:
            dotColor = p.success
            bgColor = p.successContainer.opacity(0.7)
        case .error:
            dotColor = p.error
            bgColor = p.error.opacity(0.15)
        }

        return HStack(spacing: 6) {
            if cloudSync.state == .syncing {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
            } else {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }
            Text(cloudSync.state.badgeText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(dotColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(bgColor))
    }

    private func syncScopeRow(icon: String, color: Color, title: String, detail: String, p: MD3Palette) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(color)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.onSurface)
                Text(detail)
                    .font(MD3Typography.caption)
                    .foregroundStyle(p.onSurfaceMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func pickSyncFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择 InvokeCat 云同步目录"
        panel.message = "可选择 iCloud Drive、坚果云、Dropbox、OneDrive 或 Syncthing 同步目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let current = cloudSync.currentFolderURL {
            panel.directoryURL = current
        } else if cloudSync.isICloudDriveAvailable {
            panel.directoryURL = CloudSyncFolderEngine.iCloudDriveRootURL()
        }

        if panel.runModal() == .OK, let url = panel.url {
            cloudSync.setSyncFolder(url)
        }
    }

    private func copyPassphraseToPasteboard(_ passphrase: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        // Mark as concealed/internal so InvokeCat's clipboard history ignores the sync passphrase
        let item = NSPasteboardItem()
        item.setString(passphrase, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("com.invokecat.internal"))
        pb.writeObjects([item])

        copiedPassphraseFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedPassphraseFeedback = false
        }
    }

    private static let syncDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    // MARK: - Helpers

    private func md3LabeledInput<Content: View>(_ label: String, p: MD3Palette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(p.onSurfaceVariant)
            content()
        }
    }

    private func excludedAppRow(bundleID: String, p: MD3Palette) -> some View {
        let info = resolveAppInfo(for: bundleID)
        return HStack(spacing: 10) {
            Image(nsImage: info.icon)
                .resizable()
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                    .font(MD3Typography.rowTitle)
                    .foregroundStyle(p.onSurface)
                Text(bundleID)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(p.onSurfaceMuted)
            }

            Spacer()

            Button {
                store.data.excludedBundleIDs.removeAll { $0 == bundleID }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(p.onSurfaceMuted)
            }
            .buttonStyle(.plain)
            .help("移除禁用")
        }
        .padding(.vertical, 6)
    }

    private func resolveAppInfo(for bundleID: String) -> (name: String, icon: NSImage) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            return (name, icon)
        }
        if let entry = appSearch.apps.first(where: { $0.bundleID == bundleID }) {
            return (entry.displayName, appSearch.icon(for: entry))
        }
        let fallbackIcon = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        return (bundleID, fallbackIcon)
    }

    private func addExcludedBundleID(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !store.data.excludedBundleIDs.contains(trimmed) else { return }
        store.data.excludedBundleIDs.append(trimmed)
    }

    private func pickApplicationToExclude() {
        let panel = NSOpenPanel()
        panel.title = "选择要禁用划词的应用程序"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false

        if panel.runModal() == .OK {
            for url in panel.urls {
                if let bundleID = Bundle(url: url)?.bundleIdentifier {
                    addExcludedBundleID(bundleID)
                }
            }
        }
    }

    private func addLLMChannel(name: String, baseURL: String, model: String) {
        var list = store.data.resolvedLLMChannels
        let item = LLMChannelConfig(
            name: name,
            isEnabled: true,
            baseURL: baseURL,
            apiKey: "",
            model: model
        )
        list.append(item)
        store.data.llmChannels = list
        expandedChannelID = item.id
    }

    private func deleteLLMChannel(id: UUID) {
        var list = store.data.resolvedLLMChannels
        list.removeAll { $0.id == id }
        store.data.llmChannels = list
        if expandedChannelID == id {
            expandedChannelID = nil
        }
        channelTestResults.removeValue(forKey: id)
    }

    private func channelBinding<T>(for id: UUID, keyPath: WritableKeyPath<LLMChannelConfig, T>) -> Binding<T> {
        Binding(
            get: {
                let list = store.data.resolvedLLMChannels
                if let found = list.first(where: { $0.id == id }) {
                    return found[keyPath: keyPath]
                }
                return LLMChannelConfig(name: "", baseURL: "", model: "")[keyPath: keyPath]
            },
            set: { newValue in
                var list = store.data.resolvedLLMChannels
                if let idx = list.firstIndex(where: { $0.id == id }) {
                    list[idx][keyPath: keyPath] = newValue
                    store.data.llmChannels = list
                }
            }
        )
    }

    private func runLLMTest(for channel: LLMChannelConfig) {
        let id = channel.id
        testingChannelID = id
        channelTestResults[id] = nil
        let cfg = LLMTranslateService.Config(
            baseURL: channel.baseURL,
            apiKey: channel.apiKey,
            model: channel.model,
            systemPrompt: channel.systemPrompt
        )
        Task {
            do {
                let output = try await LLMTranslateService.streamTranslate(
                    text: "serendipity",
                    targetLanguage: "zh-Hans",
                    config: cfg
                ) { _ in }
                await MainActor.run {
                    testingChannelID = nil
                    channelTestResults[id] = "✓ 连接成功：\(output.translatedText.prefix(40))"
                }
            } catch {
                await MainActor.run {
                    testingChannelID = nil
                    channelTestResults[id] = "✕ \(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - Material Design 3 Settings Card Components

struct MD3SettingsCard<Content: View>: View {
    let title: String
    let p: MD3Palette
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(p.onSurfaceVariant)
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 11) {
                content
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(p.surfaceContainerLowest)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(p.outlineVariant, lineWidth: 1)
            )
        }
    }
}

private struct MD3SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String? = nil
    let p: MD3Palette
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(MD3Typography.rowTitle)
                    .foregroundStyle(p.onSurface)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(MD3Typography.caption)
                        .foregroundStyle(p.onSurfaceMuted)
                }
            }
            Spacer(minLength: 8)
            control
        }
    }
}
