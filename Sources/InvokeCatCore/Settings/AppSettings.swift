import Foundation
import Carbon

public struct HotKeyCombo: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32 // Carbon modifier flags (cmdKey, optionKey, controlKey, shiftKey)

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let defaultLauncher = HotKeyCombo(
        keyCode: UInt32(kVK_Space),
        modifiers: UInt32(optionKey)
    )

    public static let defaultClipboard = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_V),
        modifiers: UInt32(shiftKey | cmdKey)
    )

    public static let defaultSelection = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_D),
        modifiers: UInt32(optionKey)
    )

    public static let legacyDefaultClipboard = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_V),
        modifiers: UInt32(optionKey)
    )

    public var displayString: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined()
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "⎋"
        case kVK_Delete: return "⌫"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_Help: return "Help"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "\u{60}"
        case kVK_ANSI_KeypadDecimal: return "Num ."
        case kVK_ANSI_KeypadMultiply: return "Num ×"
        case kVK_ANSI_KeypadPlus: return "Num +"
        case kVK_ANSI_KeypadClear: return "Clear"
        case kVK_ANSI_KeypadDivide: return "Num ÷"
        case kVK_ANSI_KeypadEnter: return "⌤"
        case kVK_ANSI_KeypadMinus: return "Num -"
        case kVK_ANSI_KeypadEquals: return "Num ="
        case kVK_ANSI_Keypad0...kVK_ANSI_Keypad7: return "Num \(Int(keyCode) - kVK_ANSI_Keypad0)"
        case kVK_ANSI_Keypad8: return "Num 8"
        case kVK_ANSI_Keypad9: return "Num 9"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_F20: return "F20"
        default: return "Key(\(keyCode))"
        }
    }
}

public enum ClipboardRetentionPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case oneDay
    case threeDays
    case sevenDays
    case fourteenDays
    case thirtyDays
    case ninetyDays
    case oneYear
    case forever

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oneDay: return "24 小时"
        case .threeDays: return "3 天"
        case .sevenDays: return "7 天"
        case .fourteenDays: return "14 天"
        case .thirtyDays: return "30 天"
        case .ninetyDays: return "90 天"
        case .oneYear: return "1 年"
        case .forever: return "不限制"
        }
    }

    /// Retention duration in seconds, or `nil` when unlimited (`.forever`).
    public var timeInterval: TimeInterval? {
        switch self {
        case .oneDay: return 24 * 3600
        case .threeDays: return 3 * 24 * 3600
        case .sevenDays: return 7 * 24 * 3600
        case .fourteenDays: return 14 * 24 * 3600
        case .thirtyDays: return 30 * 24 * 3600
        case .ninetyDays: return 90 * 24 * 3600
        case .oneYear: return 365 * 24 * 3600
        case .forever: return nil
        }
    }
}

public enum WindowSurfaceStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case solid
    case liquidGlass

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .solid:
            return "纯净实色（浅色白 / 深色灰）"
        case .liquidGlass:
            return "液态玻璃（Liquid Glass）"
        }
    }
}

public enum SelectionTriggerMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case hoverIcon
    case clickIcon
    case mouseButtonLongPress
    case hotKey

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hoverIcon: return "悬浮图标 · 鼠标经过（默认）"
        case .clickIcon: return "悬浮图标 · 点击触发"
        case .mouseButtonLongPress: return "长按鼠标按键（中键 / 后退键 / 前进键）"
        case .hotKey: return "自定义快捷键触发"
        }
    }
}

public enum SelectionMouseButton: Int, Codable, CaseIterable, Identifiable, Sendable {
    case middle = 2
    case back = 3
    case forward = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .middle: return "鼠标中键（滚轮按下）"
        case .back: return "鼠标后退键（侧键 Back）"
        case .forward: return "鼠标前进键（侧键 Forward）"
        }
    }
}

public struct AppFocusHotKeyRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var bundleID: String
    public var appName: String
    public var hotKey: HotKeyCombo

    public init(id: UUID = UUID(), bundleID: String, appName: String, hotKey: HotKeyCombo) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.hotKey = hotKey
    }

    public static let defaultRex = AppFocusHotKeyRule(
        bundleID: "com.superlogical.rex",
        appName: "Rex",
        hotKey: HotKeyCombo(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | cmdKey))
    )
}

public struct LLMChannelConfig: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let defaultPrompt = "你是一个精准、简洁的翻译和词典助手。将用户提供的文本准确翻译为目标语言；如果是单个单词或短语，请给出音标（如有）、常见词性与释义以及 1 个简短例句。不要输出多余寒暄。"

    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var baseURL: String
    public var apiKey: String // Allowed to be empty (e.g. local Ollama / proxy / keyless gateways)
    public var model: String
    public var systemPrompt: String

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        baseURL: String,
        apiKey: String = "",
        model: String,
        systemPrompt: String = LLMChannelConfig.defaultPrompt
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.systemPrompt = systemPrompt
    }

    /// A channel is ready whenever it is enabled and has a Base URL and Model (API Key may be empty).
    public var isReady: Bool {
        isEnabled
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ResolvedTranslationChannel: Identifiable, Equatable, Hashable, Sendable {
    public let id: String // "bilibili", "google", "systemDictionary", or "llm:<uuid>"
    public let name: String
    public let subtitle: String
    public let isEnabled: Bool

    public init(id: String, name: String, subtitle: String, isEnabled: Bool) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.isEnabled = isEnabled
    }
}

public struct AppSettingsData: Codable, Equatable, Sendable {
    public var settingsSchemaVersion: Int? = 6

    // Appearance
    public var surfaceStyle: WindowSurfaceStyle? = .solid

    // Onboarding
    public var hasCompletedOnboarding: Bool? = false

    // Hotkeys
    public var launcherHotKey: HotKeyCombo = .defaultLauncher
    public var clipboardHotKey: HotKeyCombo = .defaultClipboard

    // Input Source Auto-Switching (merged from InputPrimary)
    public var inputSourceSwitchingEnabled: Bool? = true
    public var inputSourceRules: [String: String]? = [:]
    public var defaultInputSourceID: String? = nil
    public var hasMigratedInputPrimary: Bool? = false

    // Clipboard
    public static let clipboardMaxItemsUnlimited = 0

    public var clipboardEnabled: Bool = true
    public var clipboardMaxItems: Int = 200
    public var clipboardRetentionPeriod: ClipboardRetentionPeriod? = .forever
    public var clipboardAutoPaste: Bool = true

    // Selection (划词)
    public var selectionEnabled: Bool = true
    public var selectionTriggerMode: SelectionTriggerMode? = .hoverIcon
    public var selectionMouseButton: SelectionMouseButton? = .middle
    public var selectionLongPressMs: Int? = 300
    public var selectionHotKey: HotKeyCombo? = .defaultSelection
    public var selectionHoverToTrigger: Bool? = true
    public var selectionUseCmdCFallback: Bool = true
    public var showBubbleForSameLanguage: Bool = false
    public var selectionAllowSameLanguage: Bool? = nil
    public var excludedBundleIDs: [String] = [
        "com.1password.1password",
        "com.apple.keychainaccess"
    ]

    // Target language override (empty = follow macOS system preferred language)
    public var targetLanguageOverride: String = ""

    // Built-in Translation Channels
    public var dictionaryEnabled: Bool = true
    public var bilibiliEnabled: Bool? = true
    public var bilibiliModel: BilibiliTranslateModel? = .flagship35B
    public var googleEnabled: Bool = true
    public var googleOfficialAPIKey: String = ""

    // Priority order of translation channel IDs (default: Bilibili #1, then Google, then System Dictionary, then custom LLMs)
    public var translationChannelOrder: [String]? = ["bilibili", "google", "systemDictionary"]

    // User-added LLM Channels (empty/disabled by default; once added & enabled, persists across sessions)
    public var llmChannels: [LLMChannelConfig]? = []

    // Legacy single-LLM fields kept optional for smooth migration
    public var llmEnabled: Bool? = false
    public var llmBaseURL: String? = nil
    public var llmAPIKey: String? = nil
    public var llmModel: String? = nil
    public var llmSystemPrompt: String? = nil

    // Cloud Sync (local-only configuration & sync timestamp; folder path is never synced across devices)
    public var cloudSyncEnabled: Bool? = false
    public var cloudSyncFolderPath: String? = nil
    public var cloudSyncDeviceID: String? = nil
    public var syncableSettingsUpdatedAt: Date? = nil

    // Updates (local-only preference)
    public var autoCheckUpdates: Bool? = true

    // Automation (local-only; never synced; disabled by default until user opts in)
    public var appFocusRules: [AppFocusHotKeyRule]? = nil
    public var wifiSpeakerMuteEnabled: Bool? = false
    public var wifiMuteSSIDs: String? = ""
    public var wifiUnmuteSSIDs: String? = ""
    public var wifiRestoreVolume: Int? = 50
    /// CoreAudio DeviceUID strings of output devices selected for Wi-Fi mute; `nil` = default built-in outputs.
    public var wifiTargetDeviceUIDs: [String]? = nil
    public var audioDeviceVolumeEnabled: Bool? = false
    public var audioDeviceVolumeKeyword: String? = "Celeus AirPods"
    public var audioDeviceVolumeLevel: Int? = 30
    /// Auto-hide macOS 27.3+ Protection Override Live Activity (Dynamic Island pill) for all clients.
    public var protectionAutoHideLiveActivity: Bool? = false
    /// Clients whose Live Activity stays visible even while `protectionAutoHideLiveActivity` is on.
    public var protectionKeepShownClientIDs: [String]? = nil
    /// Hide the fallback menu bar status item (`AXVisualSupportAgent`) left behind by hidden Live Activities.
    public var protectionHideMenuBarIcon: Bool? = false

    public init() {}

    public var resolvedProtectionAutoHideLiveActivity: Bool {
        protectionAutoHideLiveActivity ?? false
    }

    public var resolvedProtectionKeepShownClientIDs: [String] {
        protectionKeepShownClientIDs ?? []
    }

    public var resolvedProtectionHideMenuBarIcon: Bool {
        protectionHideMenuBarIcon ?? false
    }

    public var resolvedAudioDeviceVolumeEnabled: Bool {
        audioDeviceVolumeEnabled ?? false
    }

    public var resolvedAudioDeviceVolumeKeyword: String {
        audioDeviceVolumeKeyword ?? "Celeus AirPods"
    }

    public var resolvedAudioDeviceVolumeLevel: Int {
        min(100, max(0, audioDeviceVolumeLevel ?? 30))
    }

    public var resolvedAppFocusRules: [AppFocusHotKeyRule] {
        appFocusRules ?? [AppFocusHotKeyRule.defaultRex]
    }

    public var resolvedWifiSpeakerMuteEnabled: Bool {
        wifiSpeakerMuteEnabled ?? false
    }

    public var resolvedWifiMuteSSIDs: [String] {
        Self.parseSSIDList(wifiMuteSSIDs ?? "")
    }

    public var resolvedWifiUnmuteSSIDs: [String] {
        Self.parseSSIDList(wifiUnmuteSSIDs ?? "")
    }

    public var resolvedWifiRestoreVolume: Int {
        min(100, max(0, wifiRestoreVolume ?? 50))
    }

    /// Deduplicates scanned SSIDs keeping each SSID's strongest RSSI, ordered by signal strength then name.
    public static func sortedUniqueScannedSSIDs(_ entries: [(ssid: String, rssi: Int)]) -> [String] {
        var bestRSSI: [String: Int] = [:]
        for entry in entries where !entry.ssid.isEmpty {
            if entry.rssi > (bestRSSI[entry.ssid] ?? Int.min) {
                bestRSSI[entry.ssid] = entry.rssi
            }
        }
        return bestRSSI.keys.sorted { lhs, rhs in
            let l = bestRSSI[lhs] ?? Int.min
            let r = bestRSSI[rhs] ?? Int.min
            return l != r ? l > r : lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
    }

    public static func parseSSIDList(_ raw: String) -> [String] {
        raw.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "\n" || $0 == ";" || $0 == "；" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var resolvedSurfaceStyle: WindowSurfaceStyle {
        surfaceStyle ?? .solid
    }

    /// Maximum total items to keep, or `nil` when unlimited (`clipboardMaxItems <= 0`).
    public var resolvedClipboardMaxItems: Int? {
        guard clipboardMaxItems > 0 else { return nil }
        return max(20, clipboardMaxItems)
    }

    public var resolvedClipboardRetentionPeriod: ClipboardRetentionPeriod {
        clipboardRetentionPeriod ?? .forever
    }

    public var resolvedHoverToTrigger: Bool {
        resolvedTriggerMode == .hoverIcon
    }

    public var resolvedTriggerMode: SelectionTriggerMode {
        if let mode = selectionTriggerMode { return mode }
        return (selectionHoverToTrigger ?? true) ? .hoverIcon : .clickIcon
    }

    public var resolvedSelectionMouseButton: SelectionMouseButton {
        selectionMouseButton ?? .middle
    }

    public var resolvedSelectionLongPressMs: Int {
        selectionLongPressMs ?? 300
    }

    public var resolvedSelectionHotKey: HotKeyCombo {
        selectionHotKey ?? .defaultSelection
    }

    public var resolvedSelectionAllowSameLanguage: Bool {
        selectionAllowSameLanguage ?? false
    }

    public var resolvedBilibiliEnabled: Bool {
        bilibiliEnabled ?? true
    }

    public var resolvedBilibiliModel: BilibiliTranslateModel {
        bilibiliModel ?? .flagship35B
    }

    public static func llmChannelKey(_ id: UUID) -> String {
        "llm:\(id.uuidString)"
    }

    /// Returns all known translation channels (built-in + custom LLMs) in user-defined priority order.
    public var orderedTranslationChannels: [ResolvedTranslationChannel] {
        var map: [String: ResolvedTranslationChannel] = [
            "bilibili": ResolvedTranslationChannel(
                id: "bilibili",
                name: "Bilibili 翻译",
                subtitle: resolvedBilibiliModel.rawValue,
                isEnabled: resolvedBilibiliEnabled
            ),
            "google": ResolvedTranslationChannel(
                id: "google",
                name: "Google 翻译",
                subtitle: googleOfficialAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "免费接口" : "官方 API",
                isEnabled: googleEnabled
            ),
            "systemDictionary": ResolvedTranslationChannel(
                id: "systemDictionary",
                name: "系统词典",
                subtitle: "macOS 离线词典（单词/短语）",
                isEnabled: dictionaryEnabled
            )
        ]

        for ch in resolvedLLMChannels {
            let key = Self.llmChannelKey(ch.id)
            let displayName = ch.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? ch.model : ch.name
            map[key] = ResolvedTranslationChannel(
                id: key,
                name: displayName,
                subtitle: ch.model,
                isEnabled: ch.isReady
            )
        }

        let storedOrder = translationChannelOrder ?? ["bilibili", "google", "systemDictionary"]
        var result: [ResolvedTranslationChannel] = []
        var visited = Set<String>()

        for key in storedOrder {
            if let item = map[key], visited.insert(key).inserted {
                result.append(item)
            }
        }
        // Append any newly added channels not yet in storedOrder (keeping built-ins in canonical order first)
        for defaultKey in ["bilibili", "google", "systemDictionary"] {
            if let item = map[defaultKey], visited.insert(defaultKey).inserted {
                result.append(item)
            }
        }
        for ch in resolvedLLMChannels {
            let key = Self.llmChannelKey(ch.id)
            if let item = map[key], visited.insert(key).inserted {
                result.append(item)
            }
        }
        return result
    }

    /// Enabled translation channels in priority order (the first one is the sole default channel used on selection).
    public var enabledTranslationChannelsInPriorityOrder: [ResolvedTranslationChannel] {
        orderedTranslationChannels.filter { $0.isEnabled }
    }

    public mutating func moveTranslationChannel(id: String, delta: Int) {
        var keys = orderedTranslationChannels.map { $0.id }
        guard let idx = keys.firstIndex(of: id) else { return }
        let target = idx + delta
        guard keys.indices.contains(target) else { return }
        keys.swapAt(idx, target)
        translationChannelOrder = keys
    }

    public var resolvedLLMChannels: [LLMChannelConfig] {
        llmChannels ?? []
    }

    public var activeLLMChannels: [LLMChannelConfig] {
        resolvedLLMChannels.filter { $0.isReady }
    }

    public var resolvedInputSourceSwitchingEnabled: Bool {
        inputSourceSwitchingEnabled ?? true
    }

    public var resolvedInputSourceRules: [String: String] {
        inputSourceRules ?? [:]
    }

    public func targetInputSourceID(for bundleID: String) -> String? {
        resolvedInputSourceRules[bundleID] ?? defaultInputSourceID
    }

    public mutating func setInputSourceRule(bundleID: String, sourceID: String?) {
        var rules = resolvedInputSourceRules
        if let sourceID, !sourceID.isEmpty {
            rules[bundleID] = sourceID
        } else {
            rules.removeValue(forKey: bundleID)
        }
        inputSourceRules = rules
    }

    public var resolvedCloudSyncEnabled: Bool {
        cloudSyncEnabled ?? false
    }

    public var resolvedAutoCheckUpdates: Bool {
        autoCheckUpdates ?? true
    }

    public var resolvedSyncableSettingsUpdatedAt: Date {
        syncableSettingsUpdatedAt ?? .distantPast
    }

    public func extractSyncableSettings() -> SyncableSettingsPayload {
        SyncableSettingsPayload(from: self)
    }

    public mutating func applySyncableSettings(_ payload: SyncableSettingsPayload, updatedAt: Date) {
        payload.apply(to: &self)
        syncableSettingsUpdatedAt = CloudSyncMerger.normalizedTimestamp(updatedAt)
    }
}

public final class AppSettingsStore: ObservableObject {
    public static let shared = AppSettingsStore()

    @Published public var data: AppSettingsData {
        didSet {
            if !isLoading {
                let syncableChanged = oldValue.extractSyncableSettings() != data.extractSyncableSettings()
                if syncableChanged && !isApplyingRemoteSync {
                    isLoading = true
                    data.syncableSettingsUpdatedAt = CloudSyncMerger.normalizedTimestamp(Date())
                    isLoading = false
                }
                save()
                if syncableChanged && !isApplyingRemoteSync {
                    onSyncableSettingsChanged?()
                }
            }
        }
    }

    public var onSyncableSettingsChanged: (() -> Void)?

    private var isLoading = false
    private var isApplyingRemoteSync = false
    private let fileURL: URL
    private let legacyInputPrimaryDefaults: UserDefaults?

    public static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("InvokeCat", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public init(fileURL: URL? = nil, legacyInputPrimaryDefaults: UserDefaults? = UserDefaults(suiteName: "local.inputprimary")) {
        self.fileURL = fileURL ?? Self.appSupportDirectory.appendingPathComponent("settings.json")
        self.legacyInputPrimaryDefaults = legacyInputPrimaryDefaults
        self.data = AppSettingsData()
        load()
    }

    public func load() {
        isLoading = true
        defer { isLoading = false }
        var decoded: AppSettingsData
        var migrated = false

        if FileManager.default.fileExists(atPath: fileURL.path),
           let raw = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(AppSettingsData.self, from: raw) {
            decoded = loaded
        } else {
            decoded = AppSettingsData()
        }

        if (decoded.settingsSchemaVersion ?? 1) < 2 {
            if decoded.clipboardHotKey == .legacyDefaultClipboard {
                decoded.clipboardHotKey = .defaultClipboard
            }
            migrated = true
        }
        if (decoded.settingsSchemaVersion ?? 1) < 3 {
            if decoded.selectionHoverToTrigger == nil {
                decoded.selectionHoverToTrigger = true
            }
            migrated = true
        }
        if (decoded.settingsSchemaVersion ?? 1) < 4 {
            decoded.surfaceStyle = .solid
            migrated = true
        }
        if (decoded.settingsSchemaVersion ?? 1) < 5 {
            // Migrate legacy single LLM channel ONLY if user actually configured a custom key or custom endpoint
            if decoded.llmChannels == nil {
                var channels: [LLMChannelConfig] = []
                let legacyKey = (decoded.llmAPIKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let legacyBase = (decoded.llmBaseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let legacyModel = (decoded.llmModel ?? "gpt-4o-mini").trimmingCharacters(in: .whitespacesAndNewlines)
                let isCustomBase = !legacyBase.isEmpty && legacyBase != "https://api.openai.com/v1"
                if !legacyKey.isEmpty || isCustomBase {
                    channels.append(LLMChannelConfig(
                        name: "大模型翻译",
                        isEnabled: decoded.llmEnabled ?? true,
                        baseURL: legacyBase.isEmpty ? "https://api.openai.com/v1" : legacyBase,
                        apiKey: legacyKey,
                        model: legacyModel.isEmpty ? "gpt-4o-mini" : legacyModel,
                        systemPrompt: decoded.llmSystemPrompt ?? LLMChannelConfig.defaultPrompt
                    ))
                }
                decoded.llmChannels = channels
            }
            decoded.settingsSchemaVersion = 5
            migrated = true
        }
        if (decoded.settingsSchemaVersion ?? 1) < 6 || decoded.hasMigratedInputPrimary != true {
            if let legacy = legacyInputPrimaryDefaults {
                let legacyRules = legacy.dictionary(forKey: "rules") as? [String: String] ?? [:]
                let legacyDefault = legacy.string(forKey: "defaultSource")
                if (decoded.inputSourceRules?.isEmpty ?? true) && !legacyRules.isEmpty {
                    decoded.inputSourceRules = legacyRules
                }
                if decoded.defaultInputSourceID == nil, let legacyDefault, !legacyDefault.isEmpty {
                    decoded.defaultInputSourceID = legacyDefault
                }
            }
            if decoded.inputSourceSwitchingEnabled == nil {
                decoded.inputSourceSwitchingEnabled = true
            }
            if decoded.inputSourceRules == nil {
                decoded.inputSourceRules = [:]
            }
            decoded.hasMigratedInputPrimary = true
            decoded.settingsSchemaVersion = 6
            migrated = true
        }
        if decoded.cloudSyncDeviceID == nil || decoded.cloudSyncDeviceID?.isEmpty == true {
            decoded.cloudSyncDeviceID = UUID().uuidString
            migrated = true
        }
        self.data = decoded
        if migrated {
            save()
        }
    }

    public func applyRemoteSyncableSettings(_ payload: SyncableSettingsPayload, updatedAt: Date) {
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }
        var copy = data
        copy.applySyncableSettings(payload, updatedAt: updatedAt)
        data = copy
    }

    public func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let raw = try encoder.encode(data)
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try raw.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            NSLog("[InvokeCat] Failed to save settings: \(error)")
        }
    }

    public var effectiveTargetLanguageCode: String {
        let trimmed = data.targetLanguageOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return LanguageDetector.systemPreferredLanguageCode()
    }
}
