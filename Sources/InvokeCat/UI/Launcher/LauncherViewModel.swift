import AppKit
import Combine
import Foundation
import InvokeCatCore

enum LauncherMode: Equatable {
    case search
    case clipboard
    case chineseNumeral
    case timeConverter
    case snippets
}

enum LauncherResultItem: Identifiable, Equatable {
    case chineseNumeral(kind: String, value: String, subtitle: String)
    case timeConversion(label: String, value: String, subtitle: String)
    case textTransform(TextTransformCandidate, source: String)
    case snippet(SnippetItem)
    case openClipboard
    case openSnippets
    case openChineseNumeral
    case openTimeConverter
    case enterCleanMode
    case openSettings(tab: SettingsTab, title: String, subtitle: String)
    case app(AppEntry)

    var isAppResult: Bool {
        if case .app = self { return true }
        return false
    }

    var id: String {
        switch self {
        case .chineseNumeral(let kind, _, _): return "cn:\(kind)"
        case .timeConversion(let label, _, _): return "time:\(label)"
        case .textTransform(let candidate, _): return "tx:\(candidate.id)"
        case .snippet(let item): return "snippet:\(item.id.uuidString)"
        case .openClipboard: return "action:clipboard"
        case .openSnippets: return "action:snippets"
        case .openChineseNumeral: return "action:chineseNumeral"
        case .openTimeConverter: return "action:timeConverter"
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

enum LauncherToastStyle: Equatable {
    case success
    case info
    case warning
}

struct LauncherToast: Equatable {
    let id: UUID
    let message: String
    let style: LauncherToastStyle

    init(id: UUID = UUID(), message: String, style: LauncherToastStyle = .success) {
        self.id = id
        self.message = message
        self.style = style
    }
}

enum ClipboardActionKind: Equatable, Hashable {
    case paste
    case copyOnly
    case addAsMemo
    case addAsSecret
    case revealInFinder
    case togglePin
    case deleteItem
    case clearUnpinned
    case clearAll
}

struct ClipboardMenuAction: Identifiable, Equatable {
    let kind: ClipboardActionKind
    let title: String
    let subtitle: String?
    let icon: String
    let shortcut: String?
    let isDestructive: Bool
    let requiresConfirmation: Bool
    let confirmationTitle: String?
    let dividerBefore: Bool

    var id: ClipboardActionKind { kind }
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var mode: LauncherMode = .search
    @Published var query: String = "" {
        didSet {
            guard isActive else { return }
            selectedIndex = 0
            recomputeResults()
        }
    }
    @Published var searchResults: [LauncherResultItem] = []
    @Published private(set) var isFilteringClipboard = false
    @Published private(set) var filteredClipboardItems: [ClipboardItem] = []
    @Published var parsedClipboardQuery: ClipboardSearchQuery = ClipboardSearchQuery.parse("")
    @Published var filteredSnippets: [SnippetItem] = []
    @Published private(set) var savedSnippetsByNormalizedContent: [String: SnippetItem] = [:]
    @Published var numeralModeItems: [LauncherResultItem] = []
    @Published var timeConverterResult: TimeConversionResult?
    @Published var timeConverterItems: [LauncherResultItem] = []
    @Published var selectedIndex: Int = 0
    @Published var toast: LauncherToast?
    @Published var focusRequestID: UUID = UUID()

    // Clipboard Cmd+K Action Menu
    @Published var isClipboardActionMenuOpen: Bool = false
    @Published var clipboardActionSelectedIndex: Int = 0
    @Published var armedDestructiveAction: ClipboardActionKind?

    // Clipboard lightweight "Add as Masked Secret" naming card
    @Published var isPresentingSecretPrompt: Bool = false
    @Published private(set) var secretPromptItem: ClipboardItem?
    @Published private(set) var secretPromptExistingSnippet: SnippetItem?
    @Published var secretDraftTitle: String = ""
    @Published var secretDraftKeyword: String = ""
    @Published var secretPromptRevealContent: Bool = false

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

    private var isActive = false
    private var searchIndex = ClipboardSearchIndex()
    private(set) var decodeCache = ClipboardDecodeCache()
    private(set) var snippetIndexRevision = 0
    private var clipboardTask: Task<Void, Never>?
    private var pendingPaste: ((ClipboardItem) -> Void)?

    init() {
        AppSearchService.shared.$apps.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isActive, self.mode == .search else { return }
                self.recomputeResults()
            }
            .store(in: &cancellables)

        ClipboardManager.shared.$items.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isActive, self.mode == .clipboard else { return }
                self.recomputeClipboard()
            }
            .store(in: &cancellables)

        SnippetStore.shared.$items.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isActive else { return }
                switch self.mode {
                case .clipboard: self.refreshSavedSnippetIndex()
                case .snippets, .search: self.recomputeResults()
                default: break
                }
            }
            .store(in: &cancellables)

        LauncherUsageStore.shared.$records.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isActive, self.mode == .search else { return }
                self.recomputeResults()
            }
            .store(in: &cancellables)
    }

    func requestSearchFocus() {
        focusRequestID = UUID()
    }

    func releaseClipboardCaches() {
        searchIndex = ClipboardSearchIndex()
        decodeCache = ClipboardDecodeCache()
    }

    func deactivate() {
        isActive = false
        cancelClipboardSearch()
        filteredClipboardItems = []
    }

    func switchMode(_ newMode: LauncherMode) {
        cancelClipboardSearch()
        mode = newMode
        if mode != .clipboard { filteredClipboardItems = [] }
        isEditingSnippet = false
        closeClipboardActionMenu()
        cancelClipboardSecretPrompt()
        revealedSnippetIDs.removeAll()
        if mode == .clipboard { refreshSavedSnippetIndex() }
        query = "" // didSet performs the only refresh for this transition.
        requestSearchFocus()
    }

    func reset(mode: LauncherMode) {
        isActive = true
        toast = nil
        switchMode(mode)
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
        if mode == .timeConverter {
            recomputeTimeConverterMode()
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
                (.openTimeConverter, "时间转换"),
                (.openClipboard, "剪切板历史"),
                (.openSnippets, "常用词与备忘"),
                (.enterCleanMode, "清洁模式")
            ]
            for app in AppSearchService.shared.apps {
                let item: LauncherResultItem = .app(app)
                candidates.append((item, app.displayName, usage.frecencyScore(for: item.id, now: now)))
            }
            for (builtIn, title) in builtIns {
                candidates.append((builtIn, title, usage.frecencyScore(for: builtIn.id, now: now)))
            }

            // Apps always take the front rows; built-in tools sit at the bottom of the idle list.
            candidates.sort { lhs, rhs in
                let lIsBuiltIn = !lhs.item.isAppResult
                let rIsBuiltIn = !rhs.item.isAppResult
                if lIsBuiltIn != rIsBuiltIn { return !lIsBuiltIn }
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

        // 1. Direct instant computation: Timestamp / Date converter & Chinese numeral converter
        let isDirectTimestamp = TimeConverter.parseTimestamp(trimmed) != nil
        let directTime = TimeConverter.convertFromLauncherQuery(trimmed, now: now)
        if let timeRes = directTime {
            for opt in timeRes.options.prefix(4) {
                items.append(.timeConversion(
                    label: opt.label,
                    value: opt.value,
                    subtitle: "\(timeRes.sourceDescription) · \(opt.detail)"
                ))
            }
        }

        let directCN = isDirectTimestamp ? nil : ChineseNumeralConverter.convertFromQuery(trimmed)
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
        if isDirectTimestamp, let tsConv = TimeConverter.convert(trimmed, now: now) {
            // Offer additional quick formats (ISO 8601 / opposite unit) right below the primary local time
            for opt in tsConv.options where opt.id == "isoLocal" || opt.id == "isoUTC" {
                items.append(.timeConversion(
                    label: opt.label,
                    value: opt.value,
                    subtitle: "\(tsConv.sourceDescription) · \(tsConv.relativeDescription)"
                ))
            }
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

        // 3 & 4. Unified pool where installed apps outrank snippets, built-in tools and settings pages.
        var launchCandidates: [(item: LauncherResultItem, title: String, score: Int, frecency: Double)] = []

        let matchedSnippets = SnippetStore.shared.search(query: trimmed).prefix(LauncherRankingPolicy.snippetMaxResults)
        for snippet in matchedSnippets {
            let raw = snippet.matchScore(for: trimmed) ?? 700
            let item: LauncherResultItem = .snippet(snippet)
            launchCandidates.append((
                item,
                snippet.displayTitle,
                LauncherRankingPolicy.adjustedSnippetScore(rawScore: raw),
                Double(snippet.useCount) * 10.0
            ))
        }

        if directCN == nil,
           let score = bestKeywordScore(
               query: trimmed,
               candidates: ["大写数字", "大写", "转大写", "金额", "人民币", "rmb", "numeral"]
           ) {
            let item: LauncherResultItem = .openChineseNumeral
            let s = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: score, usageBoost: usage.searchBoost(for: item.id, now: now))
            launchCandidates.append((item, "大写数字", s, usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["时间转换", "时间", "时间戳", "日期", "日期转换", "timestamp", "time", "date", "ts", "sj", "sjc"]
        ) {
            let item: LauncherResultItem = .openTimeConverter
            let s = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: score, usageBoost: usage.searchBoost(for: item.id, now: now))
            launchCandidates.append((item, "时间转换", s, usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["剪切板历史", "剪切板", "剪贴板历史", "剪贴板", "历史", "cb", "clip", "clipboard"]
        ) {
            let item: LauncherResultItem = .openClipboard
            let s = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: score, usageBoost: usage.searchBoost(for: item.id, now: now))
            launchCandidates.append((item, "剪切板历史", s, usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["常用词与备忘", "常用词", "常用语", "备忘录", "备忘", "银行卡", "卡号", "密码", "密钥", "snippet", "snippets", "memo", "vault", "card", "key"]
        ) {
            let item: LauncherResultItem = .openSnippets
            let s = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: score, usageBoost: usage.searchBoost(for: item.id, now: now))
            launchCandidates.append((item, "常用词与备忘", s, usage.frecencyScore(for: item.id, now: now)))
        }

        if let score = bestKeywordScore(
            query: trimmed,
            candidates: ["清洁模式", "清洁", "锁屏", "锁键盘", "擦键盘", "清灰", "clean", "cleanmode", "lock"]
        ) {
            let item: LauncherResultItem = .enterCleanMode
            let s = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: score, usageBoost: usage.searchBoost(for: item.id, now: now))
            launchCandidates.append((item, "清洁模式", s, usage.frecencyScore(for: item.id, now: now)))
        }

        if let matched = matchedSettingsItem(for: trimmed) {
            let settingsItem = matched.item
            if case .openSettings(_, let title, _) = settingsItem {
                let s = LauncherRankingPolicy.adjustedSettingsScore(rawScore: matched.score, usageBoost: usage.searchBoost(for: settingsItem.id, now: now))
                launchCandidates.append((settingsItem, title, s, usage.frecencyScore(for: settingsItem.id, now: now)))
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

    private func cancelClipboardSearch() {
        clipboardTask?.cancel()
        clipboardTask = nil
        pendingPaste = nil
        isFilteringClipboard = false
    }

    func pasteWhenReady(_ paste: @escaping (ClipboardItem) -> Void) {
        if isFilteringClipboard {
            pendingPaste = paste
        } else if let item = selectedClipboardItem {
            paste(item)
        }
    }

    private func recomputeClipboard() {
        cancelClipboardSearch()
        let parsed = ClipboardSearchQuery.parse(query)
        parsedClipboardQuery = parsed
        // ClipboardManager already orders history by pin status and creation date.
        let items = ClipboardManager.shared.items
        guard !parsed.isEmpty else {
            applyClipboardResults(items)
            return
        }
        // Keep the last rendered list in place while searching, but never act on it.
        isFilteringClipboard = true
        if isClipboardActionMenuOpen { closeClipboardActionMenu() }
        clipboardTask = Task { [weak self, searchIndex] in
            guard let results = try? await searchIndex.filter(items, query: parsed),
                  !Task.isCancelled, let self else { return }
            self.clipboardTask = nil
            self.isFilteringClipboard = false
            self.applyClipboardResults(results)
            let paste = self.pendingPaste
            self.pendingPaste = nil
            if let item = self.selectedClipboardItem { paste?(item) }
        }
    }

    private func applyClipboardResults(_ results: [ClipboardItem]) {
        filteredClipboardItems = results
        if mode == .clipboard && selectedIndex >= filteredClipboardItems.count {
            selectedIndex = max(0, filteredClipboardItems.count - 1)
        }
        if isClipboardActionMenuOpen {
            let actions = clipboardMenuActions
            if actions.isEmpty {
                closeClipboardActionMenu()
            } else if clipboardActionSelectedIndex >= actions.count {
                clipboardActionSelectedIndex = actions.count - 1
                armedDestructiveAction = nil
            }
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
        if mode == .snippets && selectedIndex >= filteredSnippets.count {
            selectedIndex = max(0, filteredSnippets.count - 1)
        }
    }

    private func refreshSavedSnippetIndex() {
        var map: [String: SnippetItem] = [:]
        for item in SnippetStore.shared.items {
            let key = item.normalizedContent
            guard !key.isEmpty, map[key] == nil else { continue }
            map[key] = item
        }
        snippetIndexRevision += 1
        savedSnippetsByNormalizedContent = map
    }

    func existingSnippet(forClipboardItem item: ClipboardItem) -> SnippetItem? {
        guard item.kind == .text, let text = item.text else { return nil }
        let normalized = SnippetItem.normalizedContentForDeduplication(text)
        guard !normalized.isEmpty else { return nil }
        return savedSnippetsByNormalizedContent[normalized]
    }

    func isClipboardItemSavedAsSnippet(_ item: ClipboardItem) -> Bool {
        existingSnippet(forClipboardItem: item) != nil
    }

    @discardableResult
    func addClipboardItemToSnippets(_ item: ClipboardItem) -> ClipboardToSnippetResult {
        let result = SnippetStore.shared.addFromClipboard(item, isSensitive: false)
        switch result {
        case .added:
            refreshSavedSnippetIndex()
            showToast("已添加到备忘", style: .success)
        case .updatedExisting:
            refreshSavedSnippetIndex()
            showToast("已更新备忘", style: .success)
        case .alreadyExists:
            refreshSavedSnippetIndex()
            showToast("该内容已在备忘中", style: .info)
        case .emptyContent:
            showToast("空白文本无法添加为备忘", style: .warning)
        case .unsupportedKind(.image):
            showToast("暂不支持将图片添加为备忘", style: .warning)
        case .unsupportedKind(.file):
            showToast("暂不支持将文件添加为备忘", style: .warning)
        case .unsupportedKind(.text):
            showToast("无法添加为备忘", style: .warning)
        }
        return result
    }

    // MARK: - Clipboard Cmd+K Action Menu & Secret Naming Card

    var clipboardMenuActions: [ClipboardMenuAction] {
        var actions: [ClipboardMenuAction] = []
        let autoPaste = AppSettingsStore.shared.data.clipboardAutoPaste

        if let item = selectedClipboardItem {
            if autoPaste {
                actions.append(ClipboardMenuAction(
                    kind: .paste,
                    title: "粘贴到上一个应用",
                    subtitle: nil,
                    icon: "doc.on.clipboard",
                    shortcut: "↩",
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: false
                ))
                actions.append(ClipboardMenuAction(
                    kind: .copyOnly,
                    title: "仅复制到剪切板",
                    subtitle: nil,
                    icon: "doc.on.doc",
                    shortcut: "⌘C",
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: false
                ))
            } else {
                actions.append(ClipboardMenuAction(
                    kind: .copyOnly,
                    title: "复制到剪切板",
                    subtitle: nil,
                    icon: "doc.on.doc",
                    shortcut: "↩",
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: false
                ))
                actions.append(ClipboardMenuAction(
                    kind: .paste,
                    title: "粘贴到上一个应用",
                    subtitle: nil,
                    icon: "doc.on.clipboard",
                    shortcut: nil,
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: false
                ))
            }

            if item.kind == .text,
               !SnippetItem.normalizedContentForDeduplication(item.text ?? "").isEmpty {
                let existing = existingSnippet(forClipboardItem: item)
                actions.append(ClipboardMenuAction(
                    kind: .addAsMemo,
                    title: existing == nil
                        ? "添加为备忘（明文）"
                        : (existing!.isSensitive ? "已在密文备忘中" : "已在备忘中"),
                    subtitle: nil,
                    icon: existing == nil ? "bookmark" : "bookmark.fill",
                    shortcut: "⌥P",
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: true
                ))

                let secretTitle: String
                if let existing {
                    secretTitle = existing.isSensitive ? "编辑密文标题 / 标签" : "转为密文（遮罩隐藏）"
                } else {
                    secretTitle = "添加为密文（遮罩）"
                }
                actions.append(ClipboardMenuAction(
                    kind: .addAsSecret,
                    title: secretTitle,
                    subtitle: nil,
                    icon: existing?.isSensitive == true ? "lock.shield.fill" : "lock.shield",
                    shortcut: nil,
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: false
                ))
            } else if item.kind == .file, !(item.filePaths ?? []).isEmpty {
                actions.append(ClipboardMenuAction(
                    kind: .revealInFinder,
                    title: "在 Finder 中显示",
                    subtitle: nil,
                    icon: "folder",
                    shortcut: nil,
                    isDestructive: false,
                    requiresConfirmation: false,
                    confirmationTitle: nil,
                    dividerBefore: true
                ))
            }

            actions.append(ClipboardMenuAction(
                kind: .togglePin,
                title: item.isPinned ? "取消置顶" : "置顶此条目",
                subtitle: nil,
                icon: item.isPinned ? "pin.slash" : "pin",
                shortcut: "⌘P",
                isDestructive: false,
                requiresConfirmation: false,
                confirmationTitle: nil,
                dividerBefore: true
            ))

            actions.append(ClipboardMenuAction(
                kind: .deleteItem,
                title: "删除此条目",
                subtitle: nil,
                icon: "trash",
                shortcut: "⌘⌫",
                isDestructive: true,
                requiresConfirmation: false,
                confirmationTitle: nil,
                dividerBefore: false
            ))
        }

        let totalCount = ClipboardManager.shared.items.count
        let unpinnedCount = ClipboardManager.shared.items.filter { !$0.isPinned }.count

        if unpinnedCount > 0 {
            actions.append(ClipboardMenuAction(
                kind: .clearUnpinned,
                title: "清空未置顶历史",
                subtitle: "\(unpinnedCount) 条",
                icon: "trash.slash",
                shortcut: nil,
                isDestructive: true,
                requiresConfirmation: true,
                confirmationTitle: "再次按 ↩ 确认清空未置顶（\(unpinnedCount) 条）",
                dividerBefore: !actions.isEmpty
            ))
        }

        if totalCount > 0 {
            actions.append(ClipboardMenuAction(
                kind: .clearAll,
                title: "清空全部剪切板历史",
                subtitle: "\(totalCount) 条",
                icon: "xmark.bin",
                shortcut: nil,
                isDestructive: true,
                requiresConfirmation: true,
                confirmationTitle: "再次按 ↩ 确认清空全部（\(totalCount) 条）",
                dividerBefore: unpinnedCount == 0 && !actions.isEmpty
            ))
        }

        return actions
    }

    var selectedClipboardAction: ClipboardMenuAction? {
        let actions = clipboardMenuActions
        guard actions.indices.contains(clipboardActionSelectedIndex) else { return nil }
        return actions[clipboardActionSelectedIndex]
    }

    func toggleClipboardActionMenu() {
        if isClipboardActionMenuOpen {
            closeClipboardActionMenu()
        } else {
            openClipboardActionMenu()
        }
    }

    func openClipboardActionMenu() {
        guard mode == .clipboard, !isFilteringClipboard, !isPresentingSecretPrompt else { return }
        let actions = clipboardMenuActions
        guard !actions.isEmpty else {
            showToast("暂无可执行的操作", style: .info)
            return
        }
        clipboardActionSelectedIndex = 0
        armedDestructiveAction = nil
        isClipboardActionMenuOpen = true
    }

    func closeClipboardActionMenu() {
        isClipboardActionMenuOpen = false
        clipboardActionSelectedIndex = 0
        armedDestructiveAction = nil
    }

    func moveClipboardActionMenuSelection(delta: Int) {
        let count = clipboardMenuActions.count
        guard count > 0 else { return }
        let next = (clipboardActionSelectedIndex + delta + count) % count
        if next != clipboardActionSelectedIndex {
            clipboardActionSelectedIndex = next
            armedDestructiveAction = nil
        }
    }

    func selectClipboardActionIndex(_ index: Int) {
        let count = clipboardMenuActions.count
        guard index >= 0 && index < count else { return }
        if index != clipboardActionSelectedIndex {
            clipboardActionSelectedIndex = index
            armedDestructiveAction = nil
        }
    }

    var secretPromptMaskedPreview: String {
        guard let text = secretPromptItem?.text else { return "" }
        return SnippetItem(title: "", content: text, isSensitive: true).maskedPreview
    }

    var secretPromptRawContent: String {
        secretPromptItem?.text ?? ""
    }

    var secretPromptHeaderTitle: String {
        guard let existing = secretPromptExistingSnippet else {
            return "添加为密文备忘"
        }
        return existing.isSensitive ? "编辑密文备忘" : "转为密文备忘"
    }

    var secretPromptSubtitle: String {
        guard let existing = secretPromptExistingSnippet else {
            return "AES-256-GCM 加密 · 留空标题也可保存，填写标题后可在启动器直接搜索"
        }
        if existing.isSensitive {
            return "该内容已在密文备忘中，可直接更新标题或快捷标签"
        }
        return "该内容已在备忘中，保存后将开启遮罩隐藏并改为仅按标题/标签搜索"
    }

    @discardableResult
    func startClipboardSecretPrompt(for item: ClipboardItem) -> Bool {
        guard item.kind == .text else {
            showToast(item.kind == .image ? "暂不支持将图片添加为密文" : "暂不支持将文件添加为密文", style: .warning)
            return false
        }
        let normalized = SnippetItem.normalizedContentForDeduplication(item.text ?? "")
        guard !normalized.isEmpty else {
            showToast("空白文本无法添加为密文", style: .warning)
            return false
        }

        closeClipboardActionMenu()
        let existing = SnippetStore.shared.existingSnippet(matchingClipboardItem: item)
        secretPromptItem = item
        secretPromptExistingSnippet = existing
        secretDraftTitle = existing?.title ?? ""
        secretDraftKeyword = existing?.keyword ?? ""
        secretPromptRevealContent = false
        isPresentingSecretPrompt = true
        return true
    }

    @discardableResult
    func confirmClipboardSecretPrompt() -> ClipboardToSnippetResult? {
        guard let item = secretPromptItem else {
            cancelClipboardSecretPrompt()
            return nil
        }
        let wasAlreadySensitive = secretPromptExistingSnippet?.isSensitive ?? false
        let result = SnippetStore.shared.saveClipboardAsSecret(
            item,
            title: secretDraftTitle,
            keyword: secretDraftKeyword
        )
        cancelClipboardSecretPrompt()

        switch result {
        case .added:
            refreshSavedSnippetIndex()
            showToast("已加密保存为密文备忘", style: .success)
        case .updatedExisting:
            refreshSavedSnippetIndex()
            showToast(wasAlreadySensitive ? "已更新密文备忘" : "已转为密文并遮罩隐藏", style: .success)
        case .alreadyExists:
            refreshSavedSnippetIndex()
            showToast("该内容已在密文备忘中", style: .info)
        case .emptyContent:
            showToast("空白文本无法添加为密文", style: .warning)
        case .unsupportedKind(.image):
            showToast("暂不支持将图片添加为密文", style: .warning)
        case .unsupportedKind(.file):
            showToast("暂不支持将文件添加为密文", style: .warning)
        case .unsupportedKind(.text):
            showToast("无法添加为密文", style: .warning)
        }
        return result
    }

    func cancelClipboardSecretPrompt() {
        isPresentingSecretPrompt = false
        secretPromptItem = nil
        secretPromptExistingSnippet = nil
        secretDraftTitle = ""
        secretDraftKeyword = ""
        secretPromptRevealContent = false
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

    func recomputeTimeConverterMode() {
        let now = Date()
        if let result = TimeConverter.convert(query, now: now) {
            timeConverterResult = result
            timeConverterItems = result.options.map { opt in
                .timeConversion(label: opt.label, value: opt.value, subtitle: opt.detail)
            }
        } else {
            timeConverterResult = nil
            timeConverterItems = []
        }
        if selectedIndex >= timeConverterItems.count {
            selectedIndex = max(0, timeConverterItems.count - 1)
        }
    }

    func refreshTimeConverterNow() {
        guard mode == .timeConverter else { return }
        recomputeTimeConverterMode()
        showToast("已刷新当前时间", style: .info)
    }

    var currentCount: Int {
        switch mode {
        case .search: return searchResults.count
        case .clipboard: return isFilteringClipboard ? 0 : filteredClipboardItems.count
        case .chineseNumeral: return numeralModeItems.count
        case .timeConverter: return timeConverterItems.count
        case .snippets: return filteredSnippets.count
        }
    }

    var selectedClipboardItem: ClipboardItem? {
        isFilteringClipboard ? nil : displayedClipboardItem
    }

    var displayedClipboardItem: ClipboardItem? {
        guard mode == .clipboard, filteredClipboardItems.indices.contains(selectedIndex) else { return nil }
        return filteredClipboardItems[selectedIndex]
    }

    func moveSelection(delta: Int) {
        let count = currentCount
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func showToast(_ message: String, style: LauncherToastStyle = .success) {
        let next = LauncherToast(message: message, style: style)
        toast = next
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            if self?.toast?.id == next.id {
                self?.toast = nil
            }
        }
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
                    title: "云同步设置",
                    subtitle: "iCloud 或自定义目录加密同步"
                ),
                ["云同步", "云同步设置", "同步", "端到端加密云同步", "icloud", "sync", "cloudsync"]
            ),
            (
                .openSettings(
                    tab: .cleanMode,
                    title: "清洁模式设置",
                    subtitle: "清洁模式说明与权限"
                ),
                ["清洁模式设置", "清洁设置", "cleanmode", "cleanmodesettings", "cleansettings"]
            ),
            (
                .openSettings(
                    tab: .inputSource,
                    title: "输入法设置",
                    subtitle: "按应用切换输入法与默认输入法"
                ),
                ["输入法", "输入法设置", "默认输入法", "切换输入法", "ime", "input", "inputsource", "inputprimary"]
            ),
            (
                .openSettings(
                    tab: .selection,
                    title: "划词设置",
                    subtitle: "鼠标划词开关、触发方式与排除应用"
                ),
                ["划词", "划词设置", "鼠标划词", "selection"]
            ),
            (
                .openSettings(
                    tab: .translation,
                    title: "翻译设置",
                    subtitle: "词典、Google、Bilibili 与大模型渠道"
                ),
                ["翻译", "翻译设置", "翻译渠道设置", "大模型", "词典", "llm", "translate", "api", "openai", "deepseek"]
            ),
            (
                .openSettings(
                    tab: .hosts,
                    title: "Hosts 管理",
                    subtitle: "添加、启用或关闭本机 Hosts 分组"
                ),
                ["hosts", "hosts管理", "hosts设置", "主机映射", "域名映射"]
            ),
            (
                .openSettings(
                    tab: .automation,
                    title: "自动化设置",
                    subtitle: "Wi-Fi 自动静音输出设备与耳机自动音量"
                ),
                ["自动化", "自动化设置", "wifi", "wi-fi", "自动静音", "扬声器静音", "耳机音量"]
            ),
            (
                .openSettings(
                    tab: .shortcuts,
                    title: "快捷键设置",
                    subtitle: "启动器、剪切板、划词与应用窗口呼出"
                ),
                ["快捷键", "快捷键设置", "热键", "应用呼出", "窗口呼出", "窗口聚焦", "划词快捷键",
                 "剪切板快捷键", "剪贴板快捷键", "启动器快捷键", "hotkey", "hotkeys", "shortcut", "shortcuts"]
            ),
            (
                .openSettings(
                    tab: .general,
                    title: "应用设置",
                    subtitle: "语言、权限、开机启动与软件更新 (⌘,)"
                ),
                ["设置", "应用设置", "偏好设置", "settings", "setting", "preferences", "pref", "config"]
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
