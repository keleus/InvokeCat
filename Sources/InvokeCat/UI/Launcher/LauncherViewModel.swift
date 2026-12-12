import AppKit
import Combine
import Foundation
import InvokeCatCore

enum LauncherMode: Equatable {
    case search
    case clipboard
    case chineseNumeral
    case snippets
}

enum LauncherResultItem: Identifiable, Equatable {
    case chineseNumeral(kind: String, value: String, subtitle: String)
    case textTransform(TextTransformCandidate, source: String)
    case snippet(SnippetItem)
    case openClipboard
    case openSnippets
    case openChineseNumeral
    case enterCleanMode
    case openSettings(tab: SettingsTab, title: String, subtitle: String)
    case app(AppEntry)

    var id: String {
        switch self {
        case .chineseNumeral(let kind, _, _): return "cn:\(kind)"
        case .textTransform(let candidate, _): return "tx:\(candidate.id)"
        case .snippet(let item): return "snippet:\(item.id.uuidString)"
        case .openClipboard: return "action:clipboard"
        case .openSnippets: return "action:snippets"
        case .openChineseNumeral: return "action:chineseNumeral"
        case .enterCleanMode: return "action:cleanMode"
        case .openSettings(let tab, _, _): return "action:settings:\(tab)"
        case .app(let entry): return "app:\(entry.id)"
        }
    }
}

struct ClipboardFilterSuggestion: Identifiable, Equatable {
    let key: ClipboardFilterKey
    let op: ClipboardFilterOperator
    let value: String
    let label: String
    let detail: String?

    var id: String { "\(key.rawValue)\(op.rawValue)\(value)" }
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var mode: LauncherMode = .search
    @Published var query: String = "" {
        didSet {
            selectedIndex = 0
            recomputeResults()
        }
    }
    @Published var searchResults: [LauncherResultItem] = []
    @Published var filteredClipboardItems: [ClipboardItem] = []
    @Published var parsedClipboardQuery: ClipboardSearchQuery = ClipboardSearchQuery.parse("")
    @Published var filteredSnippets: [SnippetItem] = []
    @Published var numeralModeItems: [LauncherResultItem] = []
    @Published var imageTranslationStates: [UUID: TranslationEngineState] = [:]
    @Published var selectedIndex: Int = 0
    @Published var toastMessage: String?
    @Published var focusRequestID: UUID = UUID()

    // Inline Snippet editor inside Launcher
    @Published var isEditingSnippet: Bool = false
    @Published var editingSnippetID: UUID?
    @Published var draftSnippetTitle: String = ""
    @Published var draftSnippetKeyword: String = ""
    @Published var draftSnippetContent: String = ""
    @Published var draftSnippetSensitive: Bool = true
    @Published var draftSnippetPinned: Bool = false
    @Published var revealedSnippetIDs: Set<UUID> = []

    private var cancellables = Set<AnyCancellable>()
    private var imageTranslationTasks: [UUID: Task<Void, Never>] = [:]

    init() {
        AppSearchService.shared.$apps
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeResults()
            }
            .store(in: &cancellables)

        ClipboardManager.shared.$items
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeClipboard()
            }
            .store(in: &cancellables)

        SnippetStore.shared.$items
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.recomputeSnippets()
                if self?.mode == .search {
                    self?.recomputeResults()
                }
            }
            .store(in: &cancellables)

        LauncherUsageStore.shared.$records
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                if self?.mode == .search {
                    self?.recomputeResults()
                }
            }
            .store(in: &cancellables)

        recomputeResults()
        recomputeClipboard()
        recomputeSnippets()
    }

    func requestSearchFocus() {
        focusRequestID = UUID()
    }

    func switchMode(_ newMode: LauncherMode) {
        mode = newMode
        query = ""
        selectedIndex = 0
        isEditingSnippet = false
        revealedSnippetIDs.removeAll()
        recomputeResults()
        recomputeClipboard()
        recomputeSnippets()
        requestSearchFocus()
    }

    func reset(mode: LauncherMode) {
        self.mode = mode
        self.query = ""
        self.selectedIndex = 0
        self.toastMessage = nil
        self.isEditingSnippet = false
        self.revealedSnippetIDs.removeAll()
        recomputeResults()
        recomputeClipboard()
        recomputeSnippets()
        requestSearchFocus()
    }

    func recomputeResults() {
        if mode == .clipboard {
            recomputeClipboard()
            return
        }
        if mode == .chineseNumeral {
            recomputeChineseNumeralMode()
            return
        }
        if mode == .snippets {
            recomputeSnippets()
            return
        }

        var items: [LauncherResultItem] = []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        let usage = LauncherUsageStore.shared

        if trimmed.isEmpty {
            // Unified frequency-ranked list of ALL Apps + Built-in Features (no artificial built-in pinning)
            var candidates: [(item: LauncherResultItem, title: String, frecency: Double)] = []
            let builtIns: [(LauncherResultItem, String)] = [
                (.openChineseNumeral, "大写数字"),
                (.openClipboard, "剪切板历史"),
                (.openSnippets, "常用词与备忘"),
                (.enterCleanMode, "清洁模式")
            ]
            for (builtIn, title) in builtIns {
                candidates.append((builtIn, title, usage.frecencyScore(for: builtIn.id, now: now)))
            }
            for app in AppSearchService.shared.apps {
                let item: LauncherResultItem = .app(app)
                candidates.append((item, app.displayName, usage.frecencyScore(for: item.id, now: now)))
            }

            candidates.sort { lhs, rhs in
                if lhs.frecency != rhs.frecency { return lhs.frecency > rhs.frecency }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }

            var topItems = candidates.prefix(30).map(\.item)
            // Keep unused built-in entries reachable at the end if alphabetical ordering pushed them past 30
            let includedIDs = Set(topItems.map(\.id))
            for (builtIn, _) in builtIns where !includedIDs.contains(builtIn.id) {
                topItems.append(builtIn)
            }

            searchResults = topItems
            if selectedIndex >= topItems.count {
                selectedIndex = max(0, topItems.count - 1)
            }
            return
        }

        // 1. Direct instant computation: Chinese numeral uppercase converter (direct number or prefixed query like "大写 10")
        let directCN = ChineseNumeralConverter.convertFromQuery(trimmed)
        if let cn = directCN {
            items.append(.chineseNumeral(
                kind: "大写金额（金融）",
                value: cn.financialUppercase,
                subtitle: "输入 \(cn.normalizedInput) · ↩ 复制"
            ))
            items.append(.chineseNumeral(
                kind: "大写数字",
                value: cn.numeralUppercase,
                subtitle: "输入 \(cn.normalizedInput) · ↩ 复制"
            ))
            items.append(.chineseNumeral(
                kind: "中文小写数字",
                value: cn.numeralLowercase,
                subtitle: "输入 \(cn.normalizedInput) · ↩ 复制"
            ))
        }

        // 2. Smart auto-decode (Base64 / URL / JWT / Unicode / HTML / Hex / Timestamp) & quick encode prefixes
        let autoDecodes = TextTransformCodec.autoDetectDecodes(trimmed)
        for candidate in autoDecodes {
            items.append(.textTransform(candidate, source: trimmed))
        }
        if let firstB64 = autoDecodes.first(where: { $0.kind == .base64Decode }) {
            let reEncoded = TextTransformCandidate(
                kind: .base64Encode,
                category: .base64,
                badge: "Base64",
                title: "复制为标准 Base64 格式",
                output: Base64Codec.encode(firstB64.output)
            )
            items.append(.textTransform(reEncoded, source: firstB64.output))
        }

        if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["b64 ", "base64 "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .base64Encode,
                category: .base64,
                badge: "Base64",
                title: "Base64 编码（标准）",
                output: Base64Codec.encode(prefixPayload)
            ), source: prefixPayload))
            items.append(.textTransform(TextTransformCandidate(
                kind: .base64URLSafeEncode,
                category: .base64,
                badge: "Base64 URL",
                title: "Base64 编码（URL-Safe）",
                output: Base64Codec.encodeURLSafe(prefixPayload)
            ), source: prefixPayload))
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["url ", "urlencode "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .urlEncodeComponent,
                category: .url,
                badge: "URL Encode",
                title: "URL Encode（参数值编码）",
                output: TextTransformCodec.urlEncodeComponent(prefixPayload)
            ), source: prefixPayload))
            items.append(.textTransform(TextTransformCandidate(
                kind: .urlEncodeFull,
                category: .url,
                badge: "URL Encode",
                title: "URL Encode（保留链接结构）",
                output: TextTransformCodec.urlEncodeFull(prefixPayload)
            ), source: prefixPayload))
            if let decoded = TextTransformCodec.decodeURL(prefixPayload), decoded != prefixPayload {
                items.append(.textTransform(TextTransformCandidate(
                    kind: .urlDecode,
                    category: .url,
                    badge: "URL Decode",
                    title: "URL Decode（解码）",
                    output: decoded
                ), source: prefixPayload))
            }
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["md5 "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .md5Hash,
                category: .structured,
                badge: "MD5",
                title: "MD5 摘要",
                output: TextTransformCodec.md5Hex(prefixPayload)
            ), source: prefixPayload))
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["sha256 ", "sha "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .sha256Hash,
                category: .structured,
                badge: "SHA256",
                title: "SHA-256 摘要",
                output: TextTransformCodec.sha256Hex(prefixPayload)
            ), source: prefixPayload))
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["hex "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .hexEncode,
                category: .escape,
                badge: "Hex",
                title: "Hex 编码",
                output: TextTransformCodec.encodeHex(prefixPayload)
            ), source: prefixPayload))
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["uni ", "unicode "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .unicodeEncode,
                category: .escape,
                badge: "Unicode",
                title: "Unicode 编码",
                output: TextTransformCodec.encodeUnicode(prefixPayload)
            ), source: prefixPayload))
        } else if let prefixPayload = extractPrefixedPayload(trimmed, prefixes: ["html "]) {
            items.append(.textTransform(TextTransformCandidate(
                kind: .htmlEncode,
                category: .escape,
                badge: "HTML",
                title: "HTML 实体编码",
                output: TextTransformCodec.encodeHTML(prefixPayload)
            ), source: prefixPayload))
        }

        // 3. Direct Snippets search in main launcher
        let matchedSnippets = SnippetStore.shared.search(query: trimmed).prefix(6)
        items.append(contentsOf: matchedSnippets.map { .snippet($0) })

        // 4. Unified frequency-ranked Apps & Built-in Features
        var launchCandidates: [(item: LauncherResultItem, title: String, score: Int, frecency: Double)] = []

        if directCN == nil,
           let score = bestKeywordScore(
               query: trimmed,
               candidates: ["大写数字", "大写", "转大写", "金额", "人民币", "rmb", "numeral"]
           ) {
            let item: LauncherResultItem = .openChineseNumeral
            launchCandidates.append((item, "大写数字", score + usage.searchBoost(for: item.id, now: now), usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["剪切板历史", "剪切板", "剪贴板历史", "剪贴板", "历史", "cb", "clip", "clipboard"]
        ) {
            let item: LauncherResultItem = .openClipboard
            launchCandidates.append((item, "剪切板历史", score + usage.searchBoost(for: item.id, now: now), usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["常用词与备忘", "常用词", "常用语", "备忘录", "备忘", "银行卡", "卡号", "密码", "密钥", "snippet", "snippets", "memo", "vault", "card", "key"]
        ) {
            let item: LauncherResultItem = .openSnippets
            launchCandidates.append((item, "常用词与备忘", score + usage.searchBoost(for: item.id, now: now), usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["清洁模式", "清洁", "锁屏", "锁键盘", "擦键盘", "清灰", "clean", "cleanmode", "lock"]
        ) {
            let item: LauncherResultItem = .enterCleanMode
            launchCandidates.append((item, "清洁模式", score + usage.searchBoost(for: item.id, now: now), usage.frecencyScore(for: item.id, now: now)))
        }

        if let matched = matchedSettingsItem(for: trimmed) {
            let settingsItem = matched.item
            if case .openSettings(_, let title, _) = settingsItem {
                launchCandidates.append((settingsItem, title, matched.score + usage.searchBoost(for: settingsItem.id, now: now), usage.frecencyScore(for: settingsItem.id, now: now)))
            }
        }

        for appMatch in AppSearchService.shared.searchWithScores(query: trimmed) {
            let item: LauncherResultItem = .app(appMatch.entry)
            let boost = usage.searchBoost(for: item.id, now: now)
            let frecency = usage.frecencyScore(for: item.id, now: now)
            launchCandidates.append((item, appMatch.entry.displayName, appMatch.matchScore + boost, frecency))
        }

        launchCandidates.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.frecency != rhs.frecency { return lhs.frecency > rhs.frecency }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        items.append(contentsOf: launchCandidates.prefix(25).map(\.item))

        searchResults = items
        if selectedIndex >= items.count {
            selectedIndex = max(0, items.count - 1)
        }
    }

    private func bestKeywordScore(query: String, candidates: [String]) -> Int? {
        var best: Int?
        for candidate in candidates {
            if let s = FuzzyMatcher.matchScore(query: query, candidate: candidate, allowSubsequence: false) {
                if best == nil || s > best! {
                    best = s
                }
            }
        }
        return best
    }

    func recomputeClipboard() {
        parsedClipboardQuery = ClipboardSearchQuery.parse(query)
        filteredClipboardItems = ClipboardManager.shared.search(query: query)
        if selectedIndex >= filteredClipboardItems.count {
            selectedIndex = max(0, filteredClipboardItems.count - 1)
        }
    }

    func clipboardValueSuggestions() -> [ClipboardFilterSuggestion] {
        guard let active = parsedClipboardQuery.activeIncompleteFilter else { return [] }
        let partial = active.partialValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch active.key {
        case .app:
            return ClipboardManager.shared.distinctSourceApps()
                .filter { entry in
                    partial.isEmpty || ClipboardSearchQuery.matchesAppName(partial, appName: entry.name, bundleID: entry.bundleID)
                }
                .prefix(8)
                .map { entry in
                    ClipboardFilterSuggestion(
                        key: .app,
                        op: active.op,
                        value: entry.name,
                        label: entry.name,
                        detail: "\(entry.count)"
                    )
                }

        case .type:
            let options: [(value: String, label: String, aliases: [String])] = [
                ("image", "图片", ["image", "img", "图片", "图"]),
                ("text", "文本", ["text", "txt", "文本", "文字"]),
                ("file", "文件", ["file", "文件"])
            ]
            return options
                .filter { opt in
                    partial.isEmpty || opt.aliases.contains(where: {
                        $0.contains(partial) || PinyinEngine.matchesContiguously(query: partial, in: $0)
                    })
                }
                .map { opt in
                    ClipboardFilterSuggestion(
                        key: .type,
                        op: active.op,
                        value: opt.value,
                        label: "\(opt.value) · \(opt.label)",
                        detail: nil
                    )
                }

        case .pin:
            let options: [(value: String, label: String, aliases: [String])] = [
                ("true", "已置顶", ["true", "yes", "1", "是", "置顶", "已置顶"]),
                ("false", "未置顶", ["false", "no", "0", "否", "未置顶"])
            ]
            return options
                .filter { opt in
                    partial.isEmpty || opt.aliases.contains(where: {
                        $0.contains(partial) || PinyinEngine.matchesContiguously(query: partial, in: $0)
                    })
                }
                .map { opt in
                    ClipboardFilterSuggestion(
                        key: .pin,
                        op: active.op,
                        value: opt.value,
                        label: "\(opt.value) · \(opt.label)",
                        detail: nil
                    )
                }

        case .time:
            let options: [(value: String, label: String, aliases: [String])] = [
                ("today", "今天", ["today", "今天", "今日"]),
                ("yesterday", "昨天", ["yesterday", "昨天", "昨日"]),
                ("7d", "近 7 天", ["7d", "week", "本周", "7天"]),
                ("30d", "近 30 天", ["30d", "month", "本月", "30天"])
            ]
            return options
                .filter { opt in
                    partial.isEmpty || opt.aliases.contains(where: {
                        $0.contains(partial) || PinyinEngine.matchesContiguously(query: partial, in: $0)
                    })
                }
                .map { opt in
                    ClipboardFilterSuggestion(
                        key: .time,
                        op: active.op,
                        value: opt.value,
                        label: "\(opt.value) · \(opt.label)",
                        detail: nil
                    )
                }

        case .ocr:
            return []
        }
    }

    func removeClipboardFilter(_ token: ClipboardFilterToken) {
        query = parsedClipboardQuery.removingFilter(token)
    }

    func applyClipboardSuggestion(_ suggestion: ClipboardFilterSuggestion) {
        query = parsedClipboardQuery.applyingSuggestion(
            key: suggestion.key,
            op: suggestion.op,
            value: suggestion.value
        )
    }

    func insertClipboardFilterPrefix(_ key: ClipboardFilterKey) {
        query = parsedClipboardQuery.insertingFilterPrefix(key)
    }

    func recomputeSnippets() {
        filteredSnippets = SnippetStore.shared.search(query: query)
        if selectedIndex >= filteredSnippets.count {
            selectedIndex = max(0, filteredSnippets.count - 1)
        }
    }

    var selectedSnippetItem: SnippetItem? {
        guard mode == .snippets, filteredSnippets.indices.contains(selectedIndex) else { return nil }
        return filteredSnippets[selectedIndex]
    }

    func startNewSnippet() {
        editingSnippetID = nil
        draftSnippetTitle = ""
        draftSnippetKeyword = ""
        draftSnippetContent = ""
        draftSnippetSensitive = true
        draftSnippetPinned = false
        isEditingSnippet = true
    }

    func startEditingSnippet(_ item: SnippetItem) {
        editingSnippetID = item.id
        draftSnippetTitle = item.title
        draftSnippetKeyword = item.keyword
        draftSnippetContent = item.content
        draftSnippetSensitive = item.isSensitive
        draftSnippetPinned = item.isPinned
        isEditingSnippet = true
    }

    @discardableResult
    func saveDraftSnippet() -> Bool {
        let contentTrimmed = draftSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !contentTrimmed.isEmpty else { return false }

        if let editID = editingSnippetID,
           var existing = SnippetStore.shared.items.first(where: { $0.id == editID }) {
            existing.title = draftSnippetTitle
            existing.keyword = draftSnippetKeyword
            existing.content = draftSnippetContent
            existing.isSensitive = draftSnippetSensitive
            existing.isPinned = draftSnippetPinned
            SnippetStore.shared.update(existing)
            if draftSnippetSensitive {
                revealedSnippetIDs.remove(editID)
            }
            recomputeSnippets()
            if let idx = filteredSnippets.firstIndex(where: { $0.id == editID }) {
                selectedIndex = idx
            }
            showToast("已加密更新")
        } else {
            let added = SnippetStore.shared.add(
                title: draftSnippetTitle,
                keyword: draftSnippetKeyword,
                content: draftSnippetContent,
                isSensitive: draftSnippetSensitive,
                isPinned: draftSnippetPinned
            )
            recomputeSnippets()
            if let idx = filteredSnippets.firstIndex(where: { $0.id == added.id }) {
                selectedIndex = idx
            }
            showToast("已 AES-256 加密保存")
        }
        isEditingSnippet = false
        return true
    }

    func toggleSnippetSensitive(_ item: SnippetItem) {
        let willMask = !item.isSensitive
        SnippetStore.shared.toggleSensitive(item)
        if willMask {
            revealedSnippetIDs.remove(item.id)
        }
        showToast(willMask ? "已开启遮罩隐藏" : "已改为明文显示")
    }

    func cancelEditingSnippet() {
        isEditingSnippet = false
    }

    func recomputeChineseNumeralMode() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cn = ChineseNumeralConverter.convert(trimmed) {
            numeralModeItems = [
                .chineseNumeral(
                    kind: "大写金额（金融会计）",
                    value: cn.financialUppercase,
                    subtitle: "输入 \(cn.normalizedInput)"
                ),
                .chineseNumeral(
                    kind: "大写数字",
                    value: cn.numeralUppercase,
                    subtitle: "输入 \(cn.normalizedInput)"
                ),
                .chineseNumeral(
                    kind: "中文小写数字",
                    value: cn.numeralLowercase,
                    subtitle: "输入 \(cn.normalizedInput)"
                )
            ]
        } else {
            numeralModeItems = []
        }
        if selectedIndex >= numeralModeItems.count {
            selectedIndex = max(0, numeralModeItems.count - 1)
        }
    }

    var currentCount: Int {
        switch mode {
        case .search: return searchResults.count
        case .clipboard: return filteredClipboardItems.count
        case .chineseNumeral: return numeralModeItems.count
        case .snippets: return filteredSnippets.count
        }
    }

    var selectedClipboardItem: ClipboardItem? {
        guard mode == .clipboard, filteredClipboardItems.indices.contains(selectedIndex) else { return nil }
        return filteredClipboardItems[selectedIndex]
    }

    func moveSelection(delta: Int) {
        let count = currentCount
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func showToast(_ message: String) {
        toastMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }

    func translateClipboardImage(_ item: ClipboardItem) {
        guard item.kind == .image,
              let url = ClipboardManager.shared.imageURL(for: item) else {
            return
        }

        imageTranslationTasks[item.id]?.cancel()
        imageTranslationStates[item.id] = .loading

        let itemID = item.id
        let targetLang = AppSettingsStore.shared.effectiveTargetLanguageCode
        let model = AppSettingsStore.shared.data.resolvedBilibiliModel.rawValue

        let task = Task { [weak self] in
            let weakSelf = self
            do {
                let (encodedData, mime) = try Self.prepareImageForUpload(at: url)
                let output = try await BilibiliTranslateService.streamTranslateImage(
                    imageData: encodedData,
                    mimeType: mime,
                    targetLanguage: targetLang,
                    model: model
                ) { partial in
                    Task { @MainActor in
                        weakSelf?.imageTranslationStates[itemID] = .streaming(partial)
                    }
                }
                guard !Task.isCancelled else { return }
                weakSelf?.imageTranslationStates[itemID] = .success(output)
            } catch {
                guard !Task.isCancelled else { return }
                weakSelf?.imageTranslationStates[itemID] = .failure(error.localizedDescription)
            }
        }
        imageTranslationTasks[item.id] = task
    }

    private static func prepareImageForUpload(at url: URL) throws -> (Data, String) {
        let raw = try Data(contentsOf: url)
        guard let img = NSImage(data: raw),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return (raw, "image/png")
        }

        let maxDim: CGFloat = 1600
        let w = CGFloat(rep.pixelsWide)
        let h = CGFloat(rep.pixelsHigh)
        let scale = min(1.0, maxDim / max(w, h))

        let finalRep: NSBitmapImageRep
        if scale < 1.0 {
            let newW = max(1, Int(w * scale))
            let newH = max(1, Int(h * scale))
            let resized = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: newW,
                pixelsHigh: newH,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )!
            resized.size = NSSize(width: newW, height: newH)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: resized)
            NSGraphicsContext.current?.imageInterpolation = .high
            img.draw(in: NSRect(x: 0, y: 0, width: newW, height: newH))
            NSGraphicsContext.restoreGraphicsState()
            finalRep = resized
        } else {
            finalRep = rep
        }

        if let jpeg = finalRep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) {
            return (jpeg, "image/jpeg")
        }
        return (raw, "image/png")
    }

    private func extractPrefixedPayload(_ input: String, prefixes: [String]) -> String? {
        let lower = input.lowercased()
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let payload = String(input.dropFirst(prefix.count))
                return payload.isEmpty ? nil : payload
            }
        }
        return nil
    }

    private func matchedSettingsItem(for query: String) -> (item: LauncherResultItem, score: Int)? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let entries: [(item: LauncherResultItem, keywords: [String])] = [
            (
                .openSettings(
                    tab: .sync,
                    title: "InvokeCat 端到端加密云同步",
                    subtitle: "通过 iCloud Drive 或自定义目录同步偏好设置与加密常用词"
                ),
                ["云同步", "同步", "端到端加密云同步", "icloud", "sync", "cloudsync"]
            ),
            (
                .openSettings(
                    tab: .cleanMode,
                    title: "InvokeCat 清洁模式设置",
                    subtitle: "独立清洁模式入口、权限状态与退出说明"
                ),
                ["清洁模式设置", "清洁设置", "清洁模式", "cleanmode", "cleanmodesettings", "cleansettings"]
            ),
            (
                .openSettings(
                    tab: .inputSource,
                    title: "InvokeCat 输入法设置",
                    subtitle: "配置按应用自动切换输入法规则与默认输入法"
                ),
                ["输入法", "输入法设置", "默认输入法", "切换输入法", "ime", "input", "inputsource", "inputprimary"]
            ),
            (
                .openSettings(
                    tab: .selection,
                    title: "InvokeCat 划词设置",
                    subtitle: "配置鼠标划词开关、弹出样式（智能展开 / 小气泡）与排除应用"
                ),
                ["划词", "划词设置", "鼠标划词", "selection"]
            ),
            (
                .openSettings(
                    tab: .translation,
                    title: "InvokeCat 翻译渠道设置",
                    subtitle: "配置系统词典、Google 翻译与 OpenAI 兼容大模型 API"
                ),
                ["翻译", "翻译渠道设置", "大模型", "词典", "llm", "translate", "api", "openai", "deepseek"]
            ),
            (
                .openSettings(
                    tab: .general,
                    title: "InvokeCat 偏好设置与快捷键",
                    subtitle: "修改全局快捷键、辅助功能权限、开机启动与目标语言 (⌘,)"
                ),
                ["设置", "偏好设置", "快捷键", "热键", "settings", "setting", "preferences", "pref", "config", "hotkey", "shortcut"]
            )
        ]

        var best: (item: LauncherResultItem, score: Int)?
        for entry in entries {
            for kw in entry.keywords {
                // Avoid single-character mid-word ASCII hits (e.g. "u" matching "cloudsync")
                if let direct = FuzzyMatcher.contiguousScore(query: trimmed, candidate: kw) {
                    if trimmed.count == 1 && !kw.lowercased().hasPrefix(trimmed.lowercased()) {
                        continue
                    }
                    if best == nil || direct > best!.score {
                        best = (entry.item, direct)
                    }
                }
                if let py = FuzzyMatcher.pinyinMatchScore(query: trimmed, candidate: kw) {
                    if best == nil || py > best!.score {
                        best = (entry.item, py)
                    }
                }
            }
        }
        return best
    }
}
