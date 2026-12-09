import Foundation
import InvokeCatCore

enum SelectionRowID: Hashable {
    case autoDecode(TextTransformKind)
    case translation(String) // channel ID
    case copyAsBase64
    case openMoreTransforms
    case submenuTransform(TextTransformKind)
}

struct SelectionActionRow: Identifiable, Equatable {
    let id: SelectionRowID
    let badge: String
    let title: String
    let subtitle: String?
    let content: String
    let phonetic: String?
    let dictionaryEntries: [DictionaryEntry]
    let isLoading: Bool
    let isError: Bool
    let copyValue: String?
    let opensSubmenu: Bool
    let allowsSubmenu: Bool
    let submenuSourceLabel: String?

    init(
        id: SelectionRowID,
        badge: String,
        title: String,
        subtitle: String? = nil,
        content: String,
        phonetic: String? = nil,
        dictionaryEntries: [DictionaryEntry] = [],
        isLoading: Bool = false,
        isError: Bool = false,
        copyValue: String? = nil,
        opensSubmenu: Bool = false,
        allowsSubmenu: Bool = true,
        submenuSourceLabel: String? = nil
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.phonetic = phonetic
        self.dictionaryEntries = dictionaryEntries
        self.isLoading = isLoading
        self.isError = isError
        self.copyValue = copyValue
        self.opensSubmenu = opensSubmenu
        self.allowsSubmenu = allowsSubmenu
        self.submenuSourceLabel = submenuSourceLabel
    }
}

struct SubmenuPage: Equatable {
    let sourceLabel: String
    let inputText: String
    let candidates: [TextTransformCandidate]
    var selectedIndex: Int = 0
}

@MainActor
final class SelectionActionViewModel: ObservableObject {
    @Published var sourceText: String = ""
    @Published var autoDecodes: [TextTransformCandidate] = []
    @Published var languageResult: LanguageDetectionResult?

    // Single active translation channel (highest priority enabled channel by default)
    @Published var availableChannels: [ResolvedTranslationChannel] = []
    @Published var activeChannelID: String?
    @Published var activeTranslationState: TranslationEngineState = .idle

    @Published var selectedIndex: Int = 0
    @Published var submenuStack: [SubmenuPage] = []
    @Published var copiedRowID: SelectionRowID?
    @Published var didCopyBase64Shortcut: Bool = false
    @Published var translationTriggered: Bool = false

    var onContentHeightMayHaveChanged: (() -> Void)?

    private var activeTask: Task<Void, Never>?
    private var currentTranslationText: String?
    private var currentTranslationTarget: String?
    private var currentTranslationIsShort: Bool = false

    var isInSubmenu: Bool {
        !submenuStack.isEmpty
    }

    var currentSubmenuPage: SubmenuPage? {
        submenuStack.last
    }

    var hasAutoDecode: Bool {
        !autoDecodes.isEmpty
    }

    var isForeignLanguage: Bool {
        languageResult?.isDifferentFromTarget ?? false
    }

    var hasAnyConfiguredTranslationChannel: Bool {
        !AppSettingsStore.shared.data.enabledTranslationChannelsInPriorityOrder.isEmpty
    }

    var activeChannelName: String {
        guard let id = activeChannelID,
              let ch = availableChannels.first(where: { $0.id == id }) else {
            return "翻译"
        }
        return ch.name
    }

    func cancelAll() {
        activeTask?.cancel()
        activeTask = nil
    }

    /// Lightweight analysis on selection (zero network requests until triggered).
    @discardableResult
    func analyze(for text: String) -> Bool {
        cancelAll()
        sourceText = text
        copiedRowID = nil
        didCopyBase64Shortcut = false
        selectedIndex = 0
        submenuStack = []
        activeTranslationState = .idle
        translationTriggered = false
        currentTranslationText = nil
        currentTranslationTarget = nil
        currentTranslationIsShort = false

        let settings = AppSettingsStore.shared.data
        availableChannels = settings.enabledTranslationChannelsInPriorityOrder
        activeChannelID = nil

        let targetLang = AppSettingsStore.shared.effectiveTargetLanguageCode
        autoDecodes = TextTransformCodec.autoDetectDecodes(text)

        if let firstDecode = autoDecodes.first {
            if firstDecode.kind == .base64Decode || firstDecode.kind == .urlDecode || firstDecode.kind == .unicodeDecode || firstDecode.kind == .htmlDecode {
                languageResult = LanguageDetector.analyze(firstDecode.output, targetLanguageCode: targetLang)
                if let lang = languageResult, lang.isDifferentFromTarget, !availableChannels.isEmpty {
                    currentTranslationText = firstDecode.output
                    currentTranslationTarget = targetLang
                    currentTranslationIsShort = lang.isSingleWordOrShortPhrase
                }
            } else {
                languageResult = nil
            }
            return true
        } else {
            languageResult = LanguageDetector.analyze(text, targetLanguageCode: targetLang)
            if let lang = languageResult, lang.isDifferentFromTarget, !availableChannels.isEmpty {
                currentTranslationText = text
                currentTranslationTarget = targetLang
                currentTranslationIsShort = lang.isSingleWordOrShortPhrase
                return true
            }
            return false
        }
    }

    /// Starts ONLY the highest-priority enabled translation channel (default: Bilibili).
    func activatePendingRequests() {
        guard !translationTriggered,
              let text = currentTranslationText,
              let target = currentTranslationTarget else {
            return
        }
        let primaryID = pickBestPrimaryChannelID(for: text, isShort: currentTranslationIsShort)
        guard let primaryID else { return }
        runSingleChannel(channelID: primaryID, text: text, targetLanguage: target, isShort: currentTranslationIsShort)
    }

    /// Manually triggers translation (e.g., translating Chinese -> English on demand).
    func triggerManualTranslation() {
        availableChannels = AppSettingsStore.shared.data.enabledTranslationChannelsInPriorityOrder
        guard !availableChannels.isEmpty else { return }

        let targetLang: String
        if let lang = languageResult, !lang.isDifferentFromTarget {
            targetLang = lang.detectedCode.hasPrefix("zh") ? "en" : "zh-Hans"
        } else {
            targetLang = AppSettingsStore.shared.effectiveTargetLanguageCode
        }
        let textToTranslate = autoDecodes.first?.output ?? sourceText
        let isShort = textToTranslate.split(whereSeparator: { $0.isWhitespace }).count <= 3 && textToTranslate.count <= 40

        currentTranslationText = textToTranslate
        currentTranslationTarget = targetLang
        currentTranslationIsShort = isShort

        if let primaryID = pickBestPrimaryChannelID(for: textToTranslate, isShort: isShort) {
            runSingleChannel(channelID: primaryID, text: textToTranslate, targetLanguage: targetLang, isShort: isShort)
        }
    }

    /// Switches to another enabled channel on demand (from channel chip or Tab key).
    func switchToChannel(_ channelID: String) {
        guard channelID != activeChannelID || activeTranslationState == .idle else { return }
        guard let text = currentTranslationText ?? (autoDecodes.first?.output ?? (sourceText.isEmpty ? nil : sourceText)),
              let target = currentTranslationTarget ?? Optional(AppSettingsStore.shared.effectiveTargetLanguageCode) else {
            return
        }
        runSingleChannel(channelID: channelID, text: text, targetLanguage: target, isShort: currentTranslationIsShort)
    }

    func cycleChannel() {
        guard translationTriggered, availableChannels.count > 1 else { return }
        if let current = activeChannelID,
           let idx = availableChannels.firstIndex(where: { $0.id == current }) {
            let next = availableChannels[(idx + 1) % availableChannels.count]
            switchToChannel(next.id)
        } else if let first = availableChannels.first {
            switchToChannel(first.id)
        }
    }

    private func pickBestPrimaryChannelID(for text: String, isShort: Bool) -> String? {
        for ch in availableChannels {
            if ch.id == "systemDictionary" {
                // Only use System Dictionary as primary if text is a short word/phrase and exists in macOS dictionary
                if isShort, SystemDictionaryService.lookup(text) != nil {
                    return ch.id
                }
                continue
            }
            return ch.id
        }
        return availableChannels.first?.id
    }

    var currentSelectedIndex: Int {
        get {
            if let page = submenuStack.last {
                return page.selectedIndex
            }
            return selectedIndex
        }
        set {
            if !submenuStack.isEmpty {
                submenuStack[submenuStack.count - 1].selectedIndex = newValue
            } else {
                selectedIndex = newValue
            }
        }
    }

    var rows: [SelectionActionRow] {
        if let page = submenuStack.last {
            return page.candidates.map { item in
                SelectionActionRow(
                    id: .submenuTransform(item.kind),
                    badge: item.badge,
                    title: item.title,
                    subtitle: item.category.rawValue,
                    content: item.output,
                    copyValue: item.output,
                    allowsSubmenu: true,
                    submenuSourceLabel: item.title
                )
            }
        }

        return primaryRows
    }

    private var primaryRows: [SelectionActionRow] {
        var result: [SelectionActionRow] = []

        // 1. Auto-detected decodes (Base64 / URL / JWT / Unicode / HTML / Hex / Timestamp)
        for item in autoDecodes {
            result.append(SelectionActionRow(
                id: .autoDecode(item.kind),
                badge: item.badge,
                title: item.title,
                content: item.output,
                copyValue: item.output,
                allowsSubmenu: true,
                submenuSourceLabel: item.badge
            ))
        }

        // 2. Single Active Translation Channel (no encode/submenu action on translation results!)
        if translationTriggered, let chID = activeChannelID {
            let title = activeChannelName
            if let row = makeTranslationRow(channelID: chID, title: title, state: activeTranslationState) {
                result.append(row)
            }
        }

        // 3. Fallback preview row when input has neither auto-decode nor translation (so body is never empty)
        if !hasAutoDecode && !translationTriggered {
            let base64Value = Base64Codec.encode(sourceText)
            result.append(SelectionActionRow(
                id: .copyAsBase64,
                badge: "Base64",
                title: "Base64 编码",
                content: base64Value,
                copyValue: base64Value,
                allowsSubmenu: true,
                submenuSourceLabel: "Base64 编码"
            ))
        }

        return result
    }

    /// Copies the selected source text encoded as standard Base64 (used by footer quick action).
    @discardableResult
    func copySourceAsBase64() -> Bool {
        let input = autoDecodes.first(where: { $0.kind == .base64Decode })?.output ?? sourceText
        guard !input.isEmpty else { return false }
        let encoded = Base64Codec.encode(input)
        ClipboardManager.shared.copyPlainText(encoded, recordInHistory: true)
        copiedRowID = .copyAsBase64
        didCopyBase64Shortcut = true
        return true
    }

    /// Opens the secondary encoding/decoding submenu for the selected source text (used by footer quick action).
    @discardableResult
    func openTransformsForSource() -> Bool {
        guard !sourceText.isEmpty else { return false }
        let candidates = TextTransformCodec.secondaryMenuCandidates(for: sourceText)
        guard !candidates.isEmpty else { return false }
        copiedRowID = nil
        didCopyBase64Shortcut = false
        submenuStack.append(SubmenuPage(
            sourceLabel: "选中原文",
            inputText: sourceText,
            candidates: candidates,
            selectedIndex: 0
        ))
        onContentHeightMayHaveChanged?()
        return true
    }

    func moveSelection(delta: Int) {
        let count = rows.count
        guard count > 0 else { return }
        currentSelectedIndex = (currentSelectedIndex + delta + count) % count
    }

    @discardableResult
    func enterSubmenuForSelectedRow() -> Bool {
        let currentRows = rows
        guard currentRows.indices.contains(currentSelectedIndex) else { return false }
        return enterSubmenu(for: currentRows[currentSelectedIndex])
    }

    @discardableResult
    func enterSubmenu(for row: SelectionActionRow) -> Bool {
        guard row.allowsSubmenu else { return false }

        let targetText: String
        let label: String
        if row.opensSubmenu {
            targetText = sourceText
            label = "选中原文"
        } else if let value = row.copyValue, !value.isEmpty {
            targetText = value
            label = row.submenuSourceLabel ?? row.title
        } else {
            return false
        }

        let candidates = TextTransformCodec.secondaryMenuCandidates(for: targetText)
        guard !candidates.isEmpty else { return false }

        copiedRowID = nil
        didCopyBase64Shortcut = false
        submenuStack.append(SubmenuPage(
            sourceLabel: label,
            inputText: targetText,
            candidates: candidates,
            selectedIndex: 0
        ))
        onContentHeightMayHaveChanged?()
        return true
    }

    @discardableResult
    func popSubmenu() -> Bool {
        guard !submenuStack.isEmpty else { return false }
        submenuStack.removeLast()
        copiedRowID = nil
        didCopyBase64Shortcut = false
        onContentHeightMayHaveChanged?()
        return true
    }

    @discardableResult
    func copyRow(_ row: SelectionActionRow) -> Bool {
        guard let value = row.copyValue, !value.isEmpty else { return false }
        ClipboardManager.shared.copyPlainText(value, recordInHistory: true)
        copiedRowID = row.id
        return true
    }

    private func runSingleChannel(channelID: String, text: String, targetLanguage: String, isShort: Bool) {
        cancelAll()
        translationTriggered = true
        activeChannelID = channelID
        copiedRowID = nil

        let settings = AppSettingsStore.shared.data

        // 1. System Dictionary
        if channelID == "systemDictionary" {
            if let dictOutput = SystemDictionaryService.lookup(text) {
                activeTranslationState = .success(dictOutput)
            } else {
                activeTranslationState = .failure("系统词典未收录该词条，可按 Tab 切换其他翻译渠道")
            }
            onContentHeightMayHaveChanged?()
            return
        }

        // 2. Bilibili Index-Translate (default #1)
        if channelID == "bilibili" {
            activeTranslationState = .loading
            let model = settings.resolvedBilibiliModel.rawValue
            activeTask = Task { [weak self] in
                let weakSelf = self
                do {
                    let output = try await BilibiliTranslateService.streamTranslateText(
                        text: text,
                        targetLanguage: targetLanguage,
                        model: model
                    ) { partial in
                        Task { @MainActor in
                            weakSelf?.activeTranslationState = .streaming(partial)
                            weakSelf?.onContentHeightMayHaveChanged?()
                        }
                    }
                    guard !Task.isCancelled else { return }
                    weakSelf?.activeTranslationState = .success(output)
                    weakSelf?.onContentHeightMayHaveChanged?()
                } catch {
                    guard !Task.isCancelled else { return }
                    weakSelf?.activeTranslationState = .failure(error.localizedDescription)
                    weakSelf?.onContentHeightMayHaveChanged?()
                }
            }
            return
        }

        // 3. Google Translate
        if channelID == "google" {
            activeTranslationState = .loading
            let apiKey = settings.googleOfficialAPIKey
            activeTask = Task { [weak self] in
                do {
                    let output = try await GoogleTranslateService.translate(
                        text: text,
                        targetLanguage: targetLanguage,
                        officialAPIKey: apiKey
                    )
                    guard !Task.isCancelled else { return }
                    self?.activeTranslationState = .success(output)
                    self?.onContentHeightMayHaveChanged?()
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.activeTranslationState = .failure(error.localizedDescription)
                    self?.onContentHeightMayHaveChanged?()
                }
            }
            return
        }

        // 4. Custom LLM Channel ("llm:<uuid>")
        if channelID.hasPrefix("llm:") {
            let uuidStr = String(channelID.dropFirst(4))
            guard let uuid = UUID(uuidString: uuidStr),
                  let channel = settings.resolvedLLMChannels.first(where: { $0.id == uuid }) else {
                activeTranslationState = .failure("该大模型渠道已不存在")
                return
            }
            activeTranslationState = .loading
            let config = LLMTranslateService.Config(
                baseURL: channel.baseURL,
                apiKey: channel.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: channel.model,
                systemPrompt: channel.systemPrompt
            )
            activeTask = Task { [weak self] in
                let weakSelf = self
                do {
                    let output = try await LLMTranslateService.streamTranslate(
                        text: text,
                        targetLanguage: targetLanguage,
                        config: config
                    ) { partial in
                        Task { @MainActor in
                            weakSelf?.activeTranslationState = .streaming(partial)
                            weakSelf?.onContentHeightMayHaveChanged?()
                        }
                    }
                    guard !Task.isCancelled else { return }
                    weakSelf?.activeTranslationState = .success(output)
                    weakSelf?.onContentHeightMayHaveChanged?()
                } catch {
                    guard !Task.isCancelled else { return }
                    weakSelf?.activeTranslationState = .failure(error.localizedDescription)
                    weakSelf?.onContentHeightMayHaveChanged?()
                }
            }
        }
    }

    private func makeTranslationRow(
        channelID: String,
        title: String,
        state: TranslationEngineState
    ) -> SelectionActionRow? {
        let id = SelectionRowID.translation(channelID)
        switch state {
        case .idle:
            return nil
        case .loading:
            return SelectionActionRow(
                id: id,
                badge: title,
                title: title,
                subtitle: "翻译中…",
                content: "",
                isLoading: true,
                allowsSubmenu: false
            )
        case .streaming(let partial):
            return SelectionActionRow(
                id: id,
                badge: title,
                title: title,
                subtitle: "生成中…",
                content: partial,
                isLoading: true,
                copyValue: partial,
                allowsSubmenu: false
            )
        case .success(let output):
            return SelectionActionRow(
                id: id,
                badge: title,
                title: title,
                subtitle: output.detectedSourceLanguage.map { LanguageDetector.displayName(for: $0) },
                content: output.translatedText,
                phonetic: output.phonetic,
                dictionaryEntries: output.dictionaryEntries,
                copyValue: output.translatedText,
                allowsSubmenu: false
            )
        case .failure(let message):
            return SelectionActionRow(
                id: id,
                badge: title,
                title: title,
                subtitle: "失败",
                content: message,
                isError: true,
                allowsSubmenu: false
            )
        }
    }
}
