import Foundation
import InvokeCatCore

enum SelectionRowID: Hashable {
    case autoDecode(TextTransformKind)
    case translation(String) // channel ID
    case aiSummary
    case actionAISummary
    case actionManualTranslate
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
    let iconName: String?
    let isCompactAction: Bool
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
        iconName: String? = nil,
        isCompactAction: Bool = false,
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
        self.iconName = iconName
        self.isCompactAction = isCompactAction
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
    @Published var summaryTriggered: Bool = false
    @Published var summaryProviderLabel: String = "Bilibili"
    @Published var summaryState: TranslationEngineState = .idle
    @Published var openedFromActionMenu: Bool = false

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

    var isShowingActionMenu: Bool {
        !isInSubmenu && !hasAutoDecode && !translationTriggered && !summaryTriggered
    }

    var canReturnToActionMenu: Bool {
        !isInSubmenu && openedFromActionMenu && (summaryTriggered || translationTriggered)
    }

    var summaryModelHint: String {
        let settings = AppSettingsStore.shared.data
        if settings.resolvedBilibiliEnabled || settings.activeLLMChannels.isEmpty {
            switch settings.resolvedBilibiliModel {
            case .flagship35B: return "Bilibili · 35B"
            case .balanced9B: return "Bilibili · 9B"
            case .fast2B: return "Bilibili · 2B"
            }
        }
        return settings.activeLLMChannels.first?.name ?? "Bilibili"
    }

    var manualTranslateTitle: String {
        if let lang = languageResult, !lang.isDifferentFromTarget {
            let target = lang.detectedCode.hasPrefix("zh") ? "en" : "zh-Hans"
            return "翻译为\(LanguageDetector.displayName(for: target))"
        }
        let target = AppSettingsStore.shared.effectiveTargetLanguageCode
        return "翻译为\(LanguageDetector.displayName(for: target))"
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
        summaryTriggered = false
        summaryState = .idle
        openedFromActionMenu = false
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

        if isShowingActionMenu {
            openedFromActionMenu = true
        }
        summaryTriggered = false
        summaryState = .idle
        selectedIndex = 0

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
            onContentHeightMayHaveChanged?()
        }
    }

    /// Streams an AI summary of the selected text, defaulting to Bilibili Index-Translate model.
    func triggerAISummary() {
        let textToSummarize = (autoDecodes.first?.output ?? sourceText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSummarize.isEmpty else { return }

        cancelAll()
        if isShowingActionMenu {
            openedFromActionMenu = true
        }
        translationTriggered = false
        activeTranslationState = .idle
        summaryTriggered = true
        copiedRowID = nil
        selectedIndex = 0
        summaryState = .loading

        let settings = AppSettingsStore.shared.data
        let targetLang = AppSettingsStore.shared.effectiveTargetLanguageCode

        // Default to Bilibili model; only fall back to custom LLM if Bilibili is explicitly disabled and a custom LLM is active.
        if settings.resolvedBilibiliEnabled || settings.activeLLMChannels.isEmpty {
            let model = settings.resolvedBilibiliModel.rawValue
            summaryProviderLabel = summaryModelHint
            onContentHeightMayHaveChanged?()
            activeTask = Task { [weak self] in
                let weakSelf = self
                do {
                    let output = try await BilibiliTranslateService.streamSummarizeText(
                        text: textToSummarize,
                        targetLanguage: targetLang,
                        model: model
                    ) { partial in
                        Task { @MainActor in
                            weakSelf?.summaryState = .streaming(partial)
                            weakSelf?.onContentHeightMayHaveChanged?()
                        }
                    }
                    guard !Task.isCancelled else { return }
                    weakSelf?.summaryState = .success(output)
                    weakSelf?.onContentHeightMayHaveChanged?()
                } catch {
                    guard !Task.isCancelled else { return }
                    weakSelf?.summaryState = .failure(error.localizedDescription)
                    weakSelf?.onContentHeightMayHaveChanged?()
                }
            }
            return
        }

        if let channel = settings.activeLLMChannels.first {
            summaryProviderLabel = channel.name
            onContentHeightMayHaveChanged?()
            let config = LLMTranslateService.Config(
                baseURL: channel.baseURL,
                apiKey: channel.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: channel.model,
                systemPrompt: BilibiliTranslateService.summarySystemPrompt
            )
            activeTask = Task { [weak self] in
                let weakSelf = self
                do {
                    let output = try await LLMTranslateService.streamSummarize(
                        text: textToSummarize,
                        targetLanguage: targetLang,
                        config: config
                    ) { partial in
                        Task { @MainActor in
                            weakSelf?.summaryState = .streaming(partial)
                            weakSelf?.onContentHeightMayHaveChanged?()
                        }
                    }
                    guard !Task.isCancelled else { return }
                    weakSelf?.summaryState = .success(output)
                    weakSelf?.onContentHeightMayHaveChanged?()
                } catch {
                    guard !Task.isCancelled else { return }
                    weakSelf?.summaryState = .failure(error.localizedDescription)
                    weakSelf?.onContentHeightMayHaveChanged?()
                }
            }
        }
    }

    @discardableResult
    func returnToActionMenu() -> Bool {
        guard canReturnToActionMenu else { return false }
        cancelAll()
        summaryTriggered = false
        summaryState = .idle
        translationTriggered = false
        activeTranslationState = .idle
        copiedRowID = nil
        selectedIndex = 0
        onContentHeightMayHaveChanged?()
        return true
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

        // 2. Active AI Summary result
        if summaryTriggered, let row = makeSummaryRow(state: summaryState) {
            result.append(row)
        }

        // 3. Single Active Translation Channel (no encode/submenu action on translation results!)
        if translationTriggered, let chID = activeChannelID {
            let title = activeChannelName
            if let row = makeTranslationRow(channelID: chID, title: title, state: activeTranslationState) {
                result.append(row)
            }
        }

        // 4. Non-translatable / same-language quick action menu (AI Summary, Base64, More Encodings, Manual Translate)
        if !hasAutoDecode && !translationTriggered && !summaryTriggered {
            result.append(SelectionActionRow(
                id: .actionAISummary,
                badge: "AI",
                title: "AI 总结",
                subtitle: summaryModelHint,
                content: "",
                iconName: "sparkles",
                isCompactAction: true,
                allowsSubmenu: false
            ))

            let base64Value = Base64Codec.encode(sourceText)
            let preview = base64Value.count > 28 ? String(base64Value.prefix(28)) + "…" : base64Value
            result.append(SelectionActionRow(
                id: .copyAsBase64,
                badge: "Base64",
                title: "Base64 编码",
                subtitle: preview,
                content: "",
                iconName: "doc.on.doc",
                isCompactAction: true,
                copyValue: base64Value,
                allowsSubmenu: true,
                submenuSourceLabel: "Base64 编码"
            ))

            result.append(SelectionActionRow(
                id: .openMoreTransforms,
                badge: "编码",
                title: "其他编解码",
                subtitle: "URL / Unicode / Hex / Hash",
                content: "",
                iconName: "curlybraces",
                isCompactAction: true,
                opensSubmenu: true,
                allowsSubmenu: true,
                submenuSourceLabel: "选中原文"
            ))

            if hasAnyConfiguredTranslationChannel {
                result.append(SelectionActionRow(
                    id: .actionManualTranslate,
                    badge: "翻译",
                    title: manualTranslateTitle,
                    subtitle: availableChannels.first?.name,
                    content: "",
                    iconName: "globe",
                    isCompactAction: true,
                    allowsSubmenu: false
                ))
            }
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

    private func makeSummaryRow(state: TranslationEngineState) -> SelectionActionRow? {
        let title = "AI 总结 · \(summaryProviderLabel)"
        switch state {
        case .idle:
            return nil
        case .loading:
            return SelectionActionRow(
                id: .aiSummary,
                badge: "AI 总结",
                title: title,
                subtitle: "总结中…",
                content: "",
                isLoading: true,
                allowsSubmenu: false
            )
        case .streaming(let partial):
            return SelectionActionRow(
                id: .aiSummary,
                badge: "AI 总结",
                title: title,
                subtitle: "生成中…",
                content: partial,
                isLoading: true,
                copyValue: partial,
                allowsSubmenu: false
            )
        case .success(let output):
            return SelectionActionRow(
                id: .aiSummary,
                badge: "AI 总结",
                title: title,
                subtitle: "点击或按 ↩ 复制",
                content: output.translatedText,
                copyValue: output.translatedText,
                allowsSubmenu: false
            )
        case .failure(let message):
            return SelectionActionRow(
                id: .aiSummary,
                badge: "AI 总结",
                title: title,
                subtitle: "失败",
                content: message,
                isError: true,
                allowsSubmenu: false
            )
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
