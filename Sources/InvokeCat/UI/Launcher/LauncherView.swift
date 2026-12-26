import AppKit
import InvokeCatCore
import SwiftUI

private enum SecretPromptField: Hashable {
    case title
    case keyword
}

private enum LauncherDateFormatters {
    static let shortDateTime: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt
    }()

    static func relativeTimeString(from date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        return "\(diff / 86400)d"
    }

    static func formattedDate(_ date: Date) -> String {
        shortDateTime.string(from: date)
    }
}

struct LauncherView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onExecuteSearchItem: (LauncherResultItem, Bool) -> Void
    let onPasteClipboardItem: (ClipboardItem, Bool) -> Void
    let onExecuteClipboardAction: (ClipboardMenuAction) -> Void
    let onPasteSnippetItem: (SnippetItem, Bool) -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void
    let onFocusSearchField: () -> Void
    let onFocusSearchFieldEnd: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool
    @FocusState private var secretPromptFocus: SecretPromptField?

    var body: some View {
        let p = MD3Palette(colorScheme)
        VStack(spacing: 0) {
            LauncherTopSearchBar(
                viewModel: viewModel,
                isSearchFocused: $isSearchFocused,
                p: p
            )
            if viewModel.mode == .clipboard {
                LauncherClipboardFilterBar(
                    viewModel: viewModel,
                    onFocusSearchFieldEnd: onFocusSearchFieldEnd,
                    p: p
                )
            }
            MD3Divider()

            Group {
                switch viewModel.mode {
                case .search:
                    LauncherSearchResultsView(
                        viewModel: viewModel,
                        onExecuteSearchItem: onExecuteSearchItem,
                        p: p
                    )
                case .clipboard:
                    LauncherClipboardSplitView(
                        viewModel: viewModel,
                        onPasteClipboardItem: onPasteClipboardItem,
                        p: p
                    )
                case .chineseNumeral:
                    LauncherChineseNumeralView(
                        viewModel: viewModel,
                        onExecuteSearchItem: onExecuteSearchItem,
                        p: p
                    )
                case .timeConverter:
                    LauncherTimeConverterView(
                        viewModel: viewModel,
                        onExecuteSearchItem: onExecuteSearchItem,
                        p: p
                    )
                case .snippets:
                    LauncherSnippetsSplitView(
                        viewModel: viewModel,
                        onPasteSnippetItem: onPasteSnippetItem,
                        p: p
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            MD3Divider()
            LauncherBottomStatusBar(
                viewModel: viewModel,
                onOpenSettings: onOpenSettings,
                onFocusSearchField: onFocusSearchField,
                p: p
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(p.surfaceContainerLowest)
        .overlay {
            if viewModel.mode == .clipboard && viewModel.isClipboardActionMenuOpen {
                LauncherClipboardActionMenuOverlay(
                    viewModel: viewModel,
                    onExecuteClipboardAction: onExecuteClipboardAction,
                    onFocusSearchField: onFocusSearchField,
                    p: p
                )
                .transition(.opacity)
            }
        }
        .overlay {
            if viewModel.mode == .clipboard && viewModel.isPresentingSecretPrompt {
                LauncherClipboardSecretPromptOverlay(
                    viewModel: viewModel,
                    secretPromptFocus: $secretPromptFocus,
                    onFocusSearchField: onFocusSearchField,
                    p: p
                )
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = viewModel.toast {
                LauncherToastPill(toast: toast, p: p)
                    .padding(.bottom, 44)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.14), value: viewModel.toast)
        .animation(.easeOut(duration: 0.12), value: viewModel.isClipboardActionMenuOpen)
        .animation(.easeOut(duration: 0.14), value: viewModel.isPresentingSecretPrompt)
        .onAppear {
            triggerSearchFocus()
        }
        .onChange(of: viewModel.mode) { _, _ in
            triggerSearchFocus()
        }
        .onChange(of: viewModel.focusRequestID) { _, _ in
            triggerSearchFocus()
        }
        .onChange(of: viewModel.isEditingSnippet) { _, editing in
            if !editing {
                triggerSearchFocus()
            }
        }
        .onChange(of: viewModel.isPresentingSecretPrompt) { _, presenting in
            if presenting {
                isSearchFocused = false
                DispatchQueue.main.async {
                    secretPromptFocus = .title
                }
            } else {
                secretPromptFocus = nil
                triggerSearchFocus()
            }
        }
    }

    private func triggerSearchFocus() {
        guard !(viewModel.mode == .snippets && viewModel.isEditingSnippet) else { return }
        guard !viewModel.isPresentingSecretPrompt else { return }
        isSearchFocused = false
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }
}

// MARK: - MD3 Pill Search Header

private struct LauncherTopSearchBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    let isSearchFocused: FocusState<Bool>.Binding
    let p: MD3Palette

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                if viewModel.mode != .search {
                    Button {
                        viewModel.switchMode(.search)
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(p.primary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("返回启动器 (Esc)")
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(p.onSurfaceVariant)
                }

                TextField(searchPlaceholder, text: $viewModel.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(p.onSurface)
                    .focused(isSearchFocused)

                if !viewModel.query.isEmpty {
                    Button {
                        viewModel.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(p.onSurfaceMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(p.surfaceContainer, in: Capsule())

            if viewModel.mode == .chineseNumeral {
                MD3ChipBadge(text: "大写数字", highlighted: true)
            } else if viewModel.mode == .timeConverter {
                MD3ChipBadge(text: "时间转换", highlighted: true)
            } else if viewModel.mode == .clipboard {
                MD3ChipBadge(text: "剪切板", highlighted: true)
            } else if viewModel.mode == .snippets {
                MD3ChipBadge(text: "常用词", highlighted: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var searchPlaceholder: String {
        switch viewModel.mode {
        case .search:
            return "搜索应用、常用词、大写、数字或解码…"
        case .clipboard:
            return "搜索内容，或使用 app=、type=、pin=、time= 组合筛选…"
        case .chineseNumeral:
            return "输入数字或金额（如 10、12345.67）…"
        case .timeConverter:
            return "输入任意格式时间、时间戳或 now+1d（留空显示当前时间）…"
        case .snippets:
            return "搜索常用词标题、快捷词或备忘内容…"
        }
    }
}

// MARK: - MD3 Search Results List

private struct LauncherSearchResultsView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onExecuteSearchItem: (LauncherResultItem, Bool) -> Void
    let p: MD3Palette

    var body: some View {
        Group {
            if viewModel.searchResults.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(p.onSurfaceMuted)
                    Text("无匹配结果")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(p.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(viewModel.searchResults.enumerated()), id: \.element.id) { idx, item in
                                searchRow(item: item, index: idx, isSelected: idx == viewModel.selectedIndex)
                                    .id(item.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    .scrollContentBackground(.hidden)
                    .onChange(of: viewModel.selectedIndex) { _, newIdx in
                        if viewModel.searchResults.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(viewModel.searchResults[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    private func searchRow(item: LauncherResultItem, index: Int, isSelected: Bool) -> some View {
        Button {
            viewModel.selectedIndex = index
            onExecuteSearchItem(item, false)
        } label: {
            HStack(spacing: 11) {
                rowIcon(for: item, isSelected: isSelected)
                    .frame(width: 26, height: 26)

                HStack(spacing: 7) {
                    Text(rowTitle(for: item))
                        .font(rowTitleFont(for: item))
                        .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let inlineSub = rowInlineSubtitle(for: item), !inlineSub.isEmpty {
                        Text(inlineSub)
                            .font(MD3Typography.supporting)
                            .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.72) : p.onSurfaceMuted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 8)

                Text(rowKindLabel(for: item))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.75) : p.onSurfaceMuted)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .modifier(MD3RowBackground(p: p, isSelected: isSelected, radius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func rowIcon(for item: LauncherResultItem, isSelected: Bool) -> some View {
        let fg = isSelected ? p.primary : p.onSurfaceVariant
        let bg = isSelected ? p.surfaceContainerLowest.opacity(0.75) : p.surfaceContainer
        switch item {
        case .chineseNumeral, .openChineseNumeral:
            ZStack {
                Circle().fill(bg)
                Text("壹")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(fg)
            }
        case .timeConversion, .openTimeConverter:
            ZStack {
                Circle().fill(bg)
                Image(systemName: "clock")
                    .font(MD3Typography.control)
                    .foregroundStyle(fg)
            }
        case .textTransform(let candidate, _):
            ZStack {
                Circle().fill(bg)
                Image(systemName: candidate.isAutoDetectedDecode ? "lock.open" : "curlybraces")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(fg)
            }
        case .openClipboard:
            ZStack {
                Circle().fill(bg)
                Image(systemName: "doc.on.clipboard")
                    .font(MD3Typography.control)
                    .foregroundStyle(fg)
            }
        case .openSnippets, .snippet:
            ZStack {
                Circle().fill(bg)
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(fg)
            }
        case .enterCleanMode:
            ZStack {
                Circle().fill(bg)
                Image(systemName: "sparkles")
                    .font(MD3Typography.control)
                    .foregroundStyle(fg)
            }
        case .openSettings:
            ZStack {
                Circle().fill(bg)
                Image(systemName: "gearshape")
                    .font(MD3Typography.control)
                    .foregroundStyle(fg)
            }
        case .app(let entry):
            Image(nsImage: AppSearchService.shared.icon(for: entry))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        }
    }

    private func rowTitle(for item: LauncherResultItem) -> String {
        switch item {
        case .chineseNumeral(_, let value, _): return value
        case .timeConversion(_, let value, _): return value
        case .textTransform(let candidate, _): return candidate.output.replacingOccurrences(of: "\n", with: " ")
        case .snippet(let snippet): return snippet.displayTitle
        case .openClipboard: return "剪切板历史"
        case .openSnippets: return "常用词与备忘"
        case .openChineseNumeral: return "大写数字"
        case .openTimeConverter: return "时间转换"
        case .enterCleanMode: return "清洁模式"
        case .openSettings(_, let title, _): return title
        case .app(let entry): return entry.displayName
        }
    }

    private func rowTitleFont(for item: LauncherResultItem) -> Font {
        switch item {
        case .textTransform, .timeConversion:
            return .system(size: 12.5, weight: .medium, design: .monospaced)
        default:
            return .system(size: 13, weight: .medium)
        }
    }

    private func rowInlineSubtitle(for item: LauncherResultItem) -> String? {
        switch item {
        case .chineseNumeral(let kind, _, _): return kind
        case .timeConversion(let label, _, _): return label
        case .textTransform(let candidate, _): return candidate.title
        case .snippet(let snippet):
            let kw = snippet.keyword.isEmpty ? "" : "[\(snippet.keyword)] "
            return "\(kw)\(snippet.maskedPreview)"
        case .openClipboard: return "\(ClipboardManager.shared.items.count) 条 · \(AppSettingsStore.shared.data.clipboardHotKey.displayString)"
        case .openSnippets: return "本地加密存储 · 银行卡 / API Key / 备忘"
        case .openChineseNumeral: return "壹拾元整 · 金融大写转换"
        case .openTimeConverter: return "任意格式时间 ⇄ 秒/毫秒时间戳 · ISO 8601 · UTC"
        case .enterCleanMode: return "锁定键盘并全屏黑屏 · 移动鼠标退出"
        case .openSettings(_, _, let subtitle): return subtitle
        case .app(let entry):
            return entry.name != entry.displayName ? entry.name : nil
        }
    }

    private func rowKindLabel(for item: LauncherResultItem) -> String {
        switch item {
        case .chineseNumeral: return "大写数字"
        case .timeConversion: return "时间"
        case .textTransform(let candidate, _): return candidate.badge
        case .snippet: return "常用词"
        case .openClipboard: return "剪切板"
        case .openSnippets: return "备忘"
        case .openChineseNumeral: return "工具"
        case .openTimeConverter: return "工具"
        case .enterCleanMode: return "工具"
        case .openSettings: return "设置"
        case .app: return "应用"
        }
    }
}

// MARK: - MD3 Split Encrypted Snippets View

private struct LauncherSnippetsSplitView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onPasteSnippetItem: (SnippetItem, Bool) -> Void
    let p: MD3Palette

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("共 \(viewModel.filteredSnippets.count) 条")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(p.onSurfaceMuted)
                    Spacer()
                    Button {
                        viewModel.startNewSnippet()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("新建")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(p.onPrimaryContainer)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(p.primaryContainer, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("新建常用词 (⌘N)")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                MD3Divider()

                if viewModel.filteredSnippets.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "lock.doc")
                            .font(.system(size: 22))
                            .foregroundStyle(p.onSurfaceMuted)
                        Text(viewModel.query.isEmpty ? "暂无加密条目" : "无匹配项")
                            .font(MD3Typography.rowTitle)
                            .foregroundStyle(p.onSurfaceVariant)
                        if viewModel.query.isEmpty {
                            Button("添加银行卡 / API Key") {
                                viewModel.startNewSnippet()
                            }
                            .buttonStyle(MD3TonalButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(viewModel.filteredSnippets.enumerated()), id: \.element.id) { idx, item in
                                    snippetListRow(item: item, index: idx, isSelected: idx == viewModel.selectedIndex)
                                        .id(item.id)
                                }
                            }
                            .padding(8)
                        }
                        .scrollIndicators(.hidden)
                        .scrollContentBackground(.hidden)
                        .onChange(of: viewModel.selectedIndex) { _, newIdx in
                            if viewModel.filteredSnippets.indices.contains(newIdx) {
                                withAnimation(.easeOut(duration: 0.08)) {
                                    proxy.scrollTo(viewModel.filteredSnippets[newIdx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: 280)
            .background(p.surfaceContainerLow)

            MD3VerticalDivider()

            snippetDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(p.surfaceContainerLowest)
        }
    }

    private func snippetListRow(item: SnippetItem, index: Int, isSelected: Bool) -> some View {
        Button {
            viewModel.isEditingSnippet = false
            viewModel.selectedIndex = index
            onPasteSnippetItem(item, AppSettingsStore.shared.data.clipboardAutoPaste)
        } label: {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8.5))
                            .foregroundStyle(p.primary)
                    }
                    Text(item.displayTitle)
                        .font(MD3Typography.rowTitle)
                        .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !item.keyword.isEmpty {
                        Text(item.keyword)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isSelected ? p.primary : p.onSurfaceMuted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                isSelected ? p.surfaceContainerLowest.opacity(0.75) : p.surfaceContainer,
                                in: Capsule()
                            )
                    }
                }

                Text(item.maskedPreview)
                    .font(.system(size: 11, design: item.isSensitive ? .monospaced : .default))
                    .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.72) : p.onSurfaceMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .modifier(MD3RowBackground(p: p, isSelected: isSelected, radius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onTapGesture(count: 1) {
            viewModel.isEditingSnippet = false
            viewModel.selectedIndex = index
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                viewModel.isEditingSnippet = false
                viewModel.selectedIndex = index
                onPasteSnippetItem(item, AppSettingsStore.shared.data.clipboardAutoPaste)
            }
        )
    }

    @ViewBuilder
    private var snippetDetailPane: some View {
        if viewModel.isEditingSnippet {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(viewModel.editingSnippetID == nil ? "新建加密条目" : "编辑加密条目")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(p.onSurface)
                    Spacer()
                    Toggle("遮罩隐藏", isOn: $viewModel.draftSnippetSensitive)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(p.primary)
                    Toggle("置顶", isOn: $viewModel.draftSnippetPinned)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(p.primary)
                }

                HStack(spacing: 8) {
                    TextField("标题（如：招商银行卡 / OpenAI Key）", text: $viewModel.draftSnippetTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    TextField("标签（可选）", text: $viewModel.draftSnippetKeyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 10)
                        .frame(width: 100, height: 30)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextEditor(text: $viewModel.draftSnippetContent)
                    .font(.system(size: 12.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 8) {
                    Text("AES-256-GCM 加密存储 · 粘贴不留剪切板记录")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.onSurfaceMuted)
                    Spacer()
                    Button("取消") {
                        viewModel.cancelEditingSnippet()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    Button("加密保存") {
                        viewModel.saveDraftSnippet()
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                    .disabled(viewModel.draftSnippetContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(14)
        } else if let item = viewModel.selectedSnippetItem {
            let isRevealed = !item.isSensitive || viewModel.revealedSnippetIDs.contains(item.id)
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(item.displayTitle)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(p.onSurface)
                            if !item.keyword.isEmpty {
                                MD3ChipBadge(text: item.keyword, highlighted: true)
                            }
                            Spacer()
                            Button {
                                viewModel.toggleSnippetSensitive(item)
                            } label: {
                                HStack(spacing: 3.5) {
                                    Image(systemName: item.isSensitive ? "eye.slash" : "eye")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(item.isSensitive ? "已遮罩" : "明文")
                                        .font(.system(size: 10.5, weight: .medium))
                                }
                                .foregroundStyle(item.isSensitive ? p.onPrimaryContainer : p.onSurfaceVariant)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    item.isSensitive ? p.primaryContainer : p.surfaceContainer,
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .help(item.isSensitive ? "点击取消遮罩（改为明文显示）" : "点击开启遮罩隐藏")

                            if item.isSensitive {
                                Button {
                                    if viewModel.revealedSnippetIDs.contains(item.id) {
                                        viewModel.revealedSnippetIDs.remove(item.id)
                                    } else {
                                        viewModel.revealedSnippetIDs.insert(item.id)
                                    }
                                } label: {
                                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                                        .font(.system(size: 12))
                                        .foregroundStyle(p.primary)
                                        .frame(width: 26, height: 26)
                                        .background(p.surfaceContainer, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help(isRevealed ? "隐藏明文" : "临时显示明文")
                            }
                        }

                        Text(isRevealed ? item.content : item.maskedPreview)
                            .font(.system(size: 12.5, design: item.isSensitive ? .monospaced : .default))
                            .foregroundStyle(p.onSurface)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(p.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Text("按 ↩ 快速输入至当前光标，不会写入剪切板历史记录")
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.onSurfaceMuted)
                    }
                    .padding(14)
                }
                .scrollIndicators(.hidden)
                .scrollContentBackground(.hidden)

                MD3Divider()

                HStack(spacing: 8) {
                    Text("已使用 \(item.useCount) 次 · \(LauncherDateFormatters.formattedDate(item.updatedAt))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.onSurfaceMuted)

                    Spacer()

                    Button {
                        viewModel.startEditingSnippet(item)
                    } label: {
                        Image(systemName: "pencil")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("编辑 (⌘E)")

                    Button {
                        SnippetStore.shared.togglePin(item)
                    } label: {
                        Image(systemName: item.isPinned ? "pin.slash" : "pin")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(item.isPinned ? p.primary : p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? "取消置顶 (⌘P)" : "置顶 (⌘P)")

                    Button(role: .destructive) {
                        SnippetStore.shared.delete(item)
                    } label: {
                        Image(systemName: "trash")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("删除 (⌘⌫)")
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
            }
        } else {
            VStack(spacing: 10) {
                Text("添加常用词、地址、开票信息、模板或备忘")
                    .font(.system(size: 12.5))
                    .foregroundStyle(p.onSurfaceMuted)
                Button("新建常用词 (⌘N)") {
                    viewModel.startNewSnippet()
                }
                .buttonStyle(MD3TonalButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - MD3 Chinese Numeral Mode

private struct LauncherChineseNumeralView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onExecuteSearchItem: (LauncherResultItem, Bool) -> Void
    let p: MD3Palette

    var body: some View {
        Group {
            if viewModel.numeralModeItems.isEmpty {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(p.primaryContainer)
                            .frame(width: 48, height: 48)
                        Text("壹")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(p.onPrimaryContainer)
                    }
                    Text(viewModel.query.isEmpty ? "输入任意数字，实时转换为中文大写" : "请输入有效数字（支持小数、负号、千分位逗号）")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(p.onSurface)
                    VStack(spacing: 4) {
                        Text("10  →  壹拾元整")
                        Text("12345.67  →  壹万贰仟叁佰肆拾伍元陆角柒分")
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.onSurfaceMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(viewModel.numeralModeItems.enumerated()), id: \.element.id) { idx, item in
                        if case .chineseNumeral(let kind, let value, _) = item {
                            let isSelected = idx == viewModel.selectedIndex
                            Button {
                                viewModel.selectedIndex = idx
                                onExecuteSearchItem(item, false)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(kind)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(isSelected ? p.primary : p.onSurfaceMuted)
                                        Text(value)
                                            .font(.system(size: 18, weight: .medium))
                                            .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                                            .lineLimit(2)
                                    }

                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .modifier(MD3RowBackground(p: p, isSelected: isSelected, radius: 16, idle: p.surfaceContainerLow))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                }
                .padding(14)
            }
        }
    }
}

// MARK: - MD3 Time Converter Mode

private struct LauncherTimeConverterView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onExecuteSearchItem: (LauncherResultItem, Bool) -> Void
    let p: MD3Palette

    var body: some View {
        Group {
            if viewModel.timeConverterItems.isEmpty {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(p.primaryContainer)
                            .frame(width: 48, height: 48)
                        Image(systemName: "clock")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(p.onPrimaryContainer)
                    }
                    Text("无法识别的时间格式，请尝试以下任意写法")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(p.onSurface)
                    VStack(spacing: 4) {
                        Text("1766470930456  /  1766470930  （毫秒 / 秒级时间戳）")
                        Text("2026-12-23 14:22:10  /  2026/12/23  /  20261223")
                        Text("2026-12-23T06:22:10Z  /  2026年12月23日 14点22分")
                        Text("now  /  昨天  /  明天  /  now + 2h  /  -7d")
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.onSurfaceMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    if let result = viewModel.timeConverterResult {
                        HStack(spacing: 8) {
                            MD3ChipBadge(text: result.sourceDescription, highlighted: true)
                            Text(result.relativeDescription)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(p.onSurfaceVariant)
                            Spacer()
                            Button {
                                viewModel.refreshTimeConverterNow()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text("刷新")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .foregroundStyle(p.onSurfaceVariant)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(p.surfaceContainer, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("刷新当前时间 (⌘R)")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(p.surfaceContainerLow)

                        MD3Divider()
                    }

                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 5) {
                                ForEach(Array(viewModel.timeConverterItems.enumerated()), id: \.element.id) { idx, item in
                                    if case .timeConversion(let label, let value, let detail) = item {
                                        let isSelected = idx == viewModel.selectedIndex
                                        Button {
                                            viewModel.selectedIndex = idx
                                            onExecuteSearchItem(item, false)
                                        } label: {
                                            HStack(spacing: 12) {
                                                VStack(alignment: .leading, spacing: 2.5) {
                                                    Text(label)
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundStyle(isSelected ? p.primary : p.onSurfaceMuted)
                                                    Text(value)
                                                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                                                        .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                                                        .lineLimit(1)
                                                        .truncationMode(.tail)
                                                }

                                                Spacer(minLength: 8)

                                                Text(detail)
                                                    .font(MD3Typography.caption)
                                                    .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.75) : p.onSurfaceMuted)
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 9)
                                            .modifier(MD3RowBackground(p: p, isSelected: isSelected, radius: 14, idle: p.surfaceContainerLow))
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .id(item.id)
                                    }
                                }
                            }
                            .padding(12)
                        }
                        .scrollIndicators(.hidden)
                        .scrollContentBackground(.hidden)
                        .onChange(of: viewModel.selectedIndex) { _, newIdx in
                            if viewModel.timeConverterItems.indices.contains(newIdx) {
                                withAnimation(.easeOut(duration: 0.08)) {
                                    proxy.scrollTo(viewModel.timeConverterItems[newIdx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - MD3 Split Clipboard View

private struct LauncherClipboardFilterBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onFocusSearchFieldEnd: () -> Void
    let p: MD3Palette

    var body: some View {
        let parsed = viewModel.parsedClipboardQuery
        let suggestions = viewModel.clipboardValueSuggestions()
        let activeIncomplete = parsed.activeIncompleteFilter
        let showingSuggestions = activeIncomplete != nil && !suggestions.isEmpty

        let completedFilters: [ClipboardFilterToken] = parsed.filters.filter { token in
            if showingSuggestions, let incomplete = activeIncomplete {
                return token.range != incomplete.range
            }
            return true
        }

        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(completedFilters) { token in
                        activeFilterChip(token)
                    }

                    if showingSuggestions, let incomplete = activeIncomplete {
                        Text("\(incomplete.key.rawValue)\(incomplete.op.rawValue)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(p.primary)
                            .padding(.leading, completedFilters.isEmpty ? 0 : 4)

                        ForEach(suggestions) { suggestion in
                            Button {
                                viewModel.applyClipboardSuggestion(suggestion)
                                onFocusSearchFieldEnd()
                            } label: {
                                HStack(spacing: 4) {
                                    Text(suggestion.label)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(p.onSurface)
                                    if let detail = suggestion.detail {
                                        Text(detail)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(p.onSurfaceMuted)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(p.surfaceContainer, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(p.outlineVariant, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        if completedFilters.isEmpty {
                            Image(systemName: "line.3.horizontal.decrease")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(p.onSurfaceMuted)
                        }

                        ForEach(ClipboardFilterKey.allCases, id: \.self) { key in
                            Button {
                                viewModel.insertClipboardFilterPrefix(key)
                                onFocusSearchFieldEnd()
                            } label: {
                                HStack(spacing: 3) {
                                    Text(key.hintText)
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(p.onSurfaceVariant)
                                    Text(key.displayName)
                                        .font(.system(size: 10))
                                        .foregroundStyle(p.onSurfaceMuted)
                                }
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 3)
                                .background(p.surfaceContainerLow, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(p.outlineVariant, lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("插入 \(key.hintText) 筛选条件（支持 != 排除，空格分隔多条件）")
                        }
                    }
                }
                .padding(.vertical, 1)
            }

            if !parsed.isEmpty {
                Text(viewModel.isFilteringClipboard ? "搜索中…" : "\(viewModel.filteredClipboardItems.count) 条")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(p.onSurfaceMuted)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func activeFilterChip(_ token: ClipboardFilterToken) -> some View {
        let isNegated = token.op == .notEquals
        return HStack(spacing: 0) {
            Text(token.key.rawValue)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isNegated ? p.error : p.primary)
                .padding(.leading, 8)
                .padding(.trailing, 3)

            Text(token.op.rawValue)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(isNegated ? p.error.opacity(0.85) : p.onPrimaryContainer.opacity(0.75))
                .padding(.trailing, 3)

            Text(token.value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isNegated ? p.onSurface : p.onPrimaryContainer)
                .lineLimit(1)

            Button {
                viewModel.removeClipboardFilter(token)
                onFocusSearchFieldEnd()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isNegated ? p.error.opacity(0.85) : p.onPrimaryContainer.opacity(0.75))
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 2)
            .padding(.trailing, 3)
            .help("移除条件 \(token.rawToken)")
        }
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(isNegated ? p.error.opacity(0.14) : p.primaryContainer)
        )
        .overlay(
            Capsule()
                .strokeBorder(isNegated ? p.error.opacity(0.45) : Color.clear, lineWidth: 0.8)
        )
    }
}

private struct LauncherClipboardSplitView: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onPasteClipboardItem: (ClipboardItem, Bool) -> Void
    let p: MD3Palette

    var body: some View {
        Group {
            if viewModel.isFilteringClipboard && viewModel.filteredClipboardItems.isEmpty {
                ProgressView().controlSize(.small)
            } else if viewModel.filteredClipboardItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(p.onSurfaceMuted)
                    Text(viewModel.query.isEmpty ? "暂无剪切板历史" : "无匹配记录")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(p.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    clipboardListPane
                        .frame(width: 280)
                        .background(p.surfaceContainerLow)
                    MD3VerticalDivider()
                    LauncherClipboardPreviewPane(viewModel: viewModel, p: p)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(p.surfaceContainerLowest)
                }
                .disabled(viewModel.isFilteringClipboard)
                .allowsHitTesting(!viewModel.isFilteringClipboard)
            }
        }
    }

    private var clipboardListPane: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    let items = viewModel.filteredClipboardItems
                    ForEach(items.indices.lazy.map { (index: $0, item: items[$0]) }, id: \.item.id) { idx, item in
                        clipboardRow(item: item, index: idx, isSelected: idx == viewModel.selectedIndex)
                            .id(item.id)
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .onChange(of: viewModel.filteredClipboardItems.first?.id) { _, firstID in
                if viewModel.selectedIndex == 0, let firstID { proxy.scrollTo(firstID, anchor: .top) }
            }
            .onChange(of: viewModel.selectedIndex) { _, newIdx in
                if viewModel.filteredClipboardItems.indices.contains(newIdx) {
                    withAnimation(.easeOut(duration: 0.08)) {
                        proxy.scrollTo(viewModel.filteredClipboardItems[newIdx].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func clipboardRow(item: ClipboardItem, index: Int, isSelected: Bool) -> some View {
        Button {
            viewModel.selectedIndex = index
            onPasteClipboardItem(item, AppSettingsStore.shared.data.clipboardAutoPaste)
        } label: {
            HStack(spacing: 9) {
                clipboardLeadingVisual(item, isSelected: isSelected)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(p.primary)
                        }
                        Text(item.previewTitle)
                            .font(MD3Typography.control)
                            .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 4) {
                        if let app = item.sourceAppName, !app.isEmpty {
                            Text(app)
                        }
                        Text(LauncherDateFormatters.relativeTimeString(from: item.createdAt))
                    }
                    .font(MD3Typography.caption)
                    .foregroundStyle(isSelected ? p.onSecondaryContainer.opacity(0.72) : p.onSurfaceMuted)
                    .lineLimit(1)
                }

                Spacer(minLength: 2)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .modifier(MD3RowBackground(p: p, isSelected: isSelected, radius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onTapGesture(count: 1) {
            viewModel.selectedIndex = index
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                viewModel.selectedIndex = index
                onPasteClipboardItem(item, AppSettingsStore.shared.data.clipboardAutoPaste)
            }
        )
    }

    @ViewBuilder
    private func clipboardLeadingVisual(_ item: ClipboardItem, isSelected: Bool) -> some View {
        let fg = isSelected ? p.primary : p.onSurfaceVariant
        switch item.kind {
        case .text:
            Image(systemName: "doc.text")
                .font(.system(size: 12))
                .foregroundStyle(fg)
                .frame(width: 26, height: 26)
        case .image:
            if let thumb = ClipboardManager.shared.thumbnail(for: item) {
                Image(nsImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(p.outlineVariant, lineWidth: 1)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 12))
                    .foregroundStyle(fg)
                    .frame(width: 26, height: 26)
            }
        case .file:
            Image(systemName: "folder")
                .font(.system(size: 12))
                .foregroundStyle(fg)
                .frame(width: 26, height: 26)
        }
    }
}

actor ClipboardDecodeCache {
    private final class Entry {
        let results: [TextTransformCandidate]
        init(_ results: [TextTransformCandidate]) { self.results = results }
    }
    private let cache = NSCache<NSString, Entry>()

    init() {
        cache.countLimit = 32
        cache.totalCostLimit = 4 * 1024 * 1024
    }

    func decode(_ text: String, hash: String) -> [TextTransformCandidate] {
        if Task.isCancelled { return [] }
        if let entry = cache.object(forKey: hash as NSString) {
            return entry.results
        }
        let result = TextTransformCodec.autoDetectDecodes(text)
        if !Task.isCancelled {
            let cost = result.reduce(0) { $0 + $1.output.utf8.count }
            cache.setObject(Entry(result), forKey: hash as NSString, cost: cost)
        }
        return result
    }
}

private struct ClipboardTextPreview: View {
    let text: String
    let hash: String
    let cache: ClipboardDecodeCache
    let p: MD3Palette
    @State private var decodes: [TextTransformCandidate] = []
    @State private var expanded = false

    var body: some View {
        let limit = 4096
        let truncated = !expanded && text.utf8.count > limit && text.prefix(limit + 1).count > limit
        VStack(alignment: .leading, spacing: 12) {
            Text(truncated ? String(text.prefix(limit)) : text)
                .font(.system(size: 12.5))
                .foregroundStyle(p.onSurface)
                .lineSpacing(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if truncated {
                Button("展开全文") { expanded = true }
                    .buttonStyle(MD3TonalButtonStyle())
            }
            ForEach(decodes) { decoded in
                VStack(alignment: .leading, spacing: 4) {
                    MD3ChipBadge(text: decoded.badge, highlighted: true)
                    Text(expanded ? decoded.output : String(decoded.output.prefix(limit)))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(p.onSurface)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 12))
                    if !expanded && decoded.output.prefix(limit + 1).count > limit {
                        Button("展开完整结果") { expanded = true }
                            .buttonStyle(MD3TonalButtonStyle())
                    }
                }
            }
        }
        .task(id: hash) {
            let result = await cache.decode(text, hash: hash)
            if !Task.isCancelled { decodes = result }
        }
    }
}

private struct LauncherClipboardPreviewPane: View {
    @ObservedObject var viewModel: LauncherViewModel
    let p: MD3Palette

    private struct MetadataKey: Equatable {
        let hash: String
        let revision: Int
    }

    private struct Metadata: Sendable {
        let key: MetadataKey
        let count: Int
        let savedAsSecret: Bool?

        // Counting grapheme clusters and normalizing a long text can both scan the entire item.
        nonisolated static func load(key: MetadataKey, text: String, snippets: [String: SnippetItem]) async -> Self {
            let saved = snippets.isEmpty ? nil : snippets[SnippetItem.normalizedContentForDeduplication(text)]
            return Self(key: key, count: text.count, savedAsSecret: saved?.isSensitive)
        }
    }

    @State private var metadata: Metadata?

    var body: some View {
        if let item = viewModel.displayedClipboardItem {
            let key = MetadataKey(hash: item.contentHash, revision: viewModel.snippetIndexRevision)
            let info = metadata?.key == key ? metadata : nil
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch item.kind {
                        case .text:
                            ClipboardTextPreview(text: item.text ?? "", hash: item.contentHash,
                                                 cache: viewModel.decodeCache, p: p)
                                .id(item.contentHash)

                        case .image:
                            if let img = ClipboardManager.shared.loadPreviewImage(for: item) {
                                Image(nsImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: .infinity, maxHeight: 320)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(p.outlineVariant, lineWidth: 1)
                                    )
                            } else {
                                Text("图片文件不可用")
                                    .foregroundStyle(p.onSurfaceMuted)
                            }

                        case .file:
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(item.filePaths ?? [], id: \.self) { path in
                                    HStack(spacing: 8) {
                                        Image(nsImage: AppSearchService.shared.fileIcon(forPath: path, pointSize: 22))
                                            .resizable()
                                            .frame(width: 22, height: 22)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                                .font(MD3Typography.rowTitle)
                                                .foregroundStyle(p.onSurface)
                                            Text(path)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(p.onSurfaceMuted)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
                .scrollIndicators(.hidden)
                .scrollContentBackground(.hidden)

                MD3Divider()

                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        if let app = item.sourceAppName {
                            Text(app)
                                .fontWeight(.medium)
                                .foregroundStyle(p.onSurfaceVariant)
                        }
                        Text(LauncherDateFormatters.formattedDate(item.createdAt))
                            .foregroundStyle(p.onSurfaceMuted)
                        if item.kind == .text, let info {
                            Text("· \(info.count) 字")
                                .foregroundStyle(p.onSurfaceMuted)
                        } else if item.kind == .image, let w = item.imageWidth, let h = item.imageHeight {
                            Text("· \(w)×\(h)")
                                .foregroundStyle(p.onSurfaceMuted)
                        }
                    }
                    .font(.system(size: 10.5))
                    .lineLimit(1)

                    Spacer()

                    if item.kind == .text {
                        let isSavedToSnippets = info?.savedAsSecret != nil
                        Button {
                            viewModel.addClipboardItemToSnippets(item)
                        } label: {
                            Image(systemName: isSavedToSnippets ? "bookmark.fill" : "bookmark")
                                .font(MD3Typography.supporting)
                                .foregroundStyle(isSavedToSnippets ? p.primary : p.onSurfaceVariant)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .help(
                            !isSavedToSnippets
                                ? "添加为备忘 (⌥P)"
                                : (info?.savedAsSecret == true ? "已在密文备忘中 (⌥P)" : "已在备忘中 (⌥P)")
                        )
                    }

                    Button {
                        ClipboardManager.shared.togglePin(item)
                    } label: {
                        Image(systemName: item.isPinned ? "pin.slash" : "pin")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(item.isPinned ? p.primary : p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? "取消置顶 (⌘P)" : "置顶 (⌘P)")

                    Button(role: .destructive) {
                        ClipboardManager.shared.delete(item)
                    } label: {
                        Image(systemName: "trash")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("删除 (⌘⌫)")
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
            }
            .task(id: key) {
                guard let text = item.text else {
                    metadata = nil
                    return
                }
                let result = await Metadata.load(key: key, text: text, snippets: viewModel.savedSnippetsByNormalizedContent)
                if !Task.isCancelled { metadata = result }
            }
        } else {
            Text("选择一条记录以预览")
                .font(.system(size: 12.5))
                .foregroundStyle(p.onSurfaceMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Clipboard Cmd+K Action Menu & Secret Naming Card

private struct LauncherClipboardActionMenuOverlay: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onExecuteClipboardAction: (ClipboardMenuAction) -> Void
    let onFocusSearchField: () -> Void
    let p: MD3Palette

    var body: some View {
        let actions = viewModel.clipboardMenuActions
        ZStack(alignment: .bottomTrailing) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.closeClipboardActionMenu()
                    onFocusSearchField()
                }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "command")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.primary)
                    Text(viewModel.selectedClipboardItem?.previewTitle ?? "剪切板操作")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(p.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(p.surfaceContainerLow)

                MD3Divider()

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(actions.enumerated()), id: \.element.id) { idx, action in
                        if action.dividerBefore {
                            MD3Divider()
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                        }
                        actionMenuRow(
                            action: action,
                            index: idx,
                            isSelected: idx == viewModel.clipboardActionSelectedIndex,
                            isArmed: viewModel.armedDestructiveAction == action.kind
                        )
                    }
                }
                .padding(6)
            }
            .frame(width: 276)
            .background(p.surfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(p.outlineVariant, lineWidth: 1)
            )
            .shadow(color: p.shadowColor, radius: 14, y: 6)
            .padding(.trailing, 14)
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actionMenuRow(
        action: ClipboardMenuAction,
        index: Int,
        isSelected: Bool,
        isArmed: Bool
    ) -> some View {
        let titleText = isArmed ? (action.confirmationTitle ?? action.title) : action.title
        let iconName = isArmed ? "exclamationmark.triangle.fill" : action.icon
        let foreground: Color = {
            if isArmed || action.isDestructive { return p.error }
            return isSelected ? p.onSecondaryContainer : p.onSurface
        }()
        let iconColor: Color = {
            if isArmed || action.isDestructive { return p.error }
            return isSelected ? p.primary : p.onSurfaceVariant
        }()
        let rowBackground: Color = {
            if isArmed { return p.error.opacity(0.16) }
            if isSelected { return action.isDestructive ? p.error.opacity(0.12) : p.secondaryContainer }
            return Color.clear
        }()

        return Button {
            viewModel.selectClipboardActionIndex(index)
            onExecuteClipboardAction(action)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 16)

                Text(titleText)
                    .font(.system(size: 12, weight: (isSelected || isArmed) ? .medium : .regular))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if !isArmed, let subtitle = action.subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(action.isDestructive ? p.error.opacity(0.8) : p.onSurfaceMuted)
                }

                if !isArmed, let shortcut = action.shortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(
                            action.isDestructive
                                ? p.error.opacity(0.85)
                                : (isSelected ? p.onSecondaryContainer.opacity(0.8) : p.onSurfaceVariant)
                        )
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? p.surfaceContainerLowest.opacity(0.75) : p.surfaceContainer)
                        )
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(rowBackground)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                viewModel.selectClipboardActionIndex(index)
            }
        }
    }
}

private struct LauncherClipboardSecretPromptOverlay: View {
    @ObservedObject var viewModel: LauncherViewModel
    let secretPromptFocus: FocusState<SecretPromptField?>.Binding
    let onFocusSearchField: () -> Void
    let p: MD3Palette

    var body: some View {
        ZStack {
            Color.black.opacity(p.isDark ? 0.44 : 0.22)
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.cancelClipboardSecretPrompt()
                    onFocusSearchField()
                }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(p.primaryContainer)
                            .frame(width: 28, height: 28)
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(p.primary)
                    }

                    Text(viewModel.secretPromptHeaderTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(p.onSurface)

                    Spacer()

                    Button {
                        viewModel.cancelClipboardSecretPrompt()
                        onFocusSearchField()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(p.onSurfaceMuted)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("取消 (Esc)")
                }

                HStack(alignment: .center, spacing: 8) {
                    Text(
                        viewModel.secretPromptRevealContent
                            ? viewModel.secretPromptRawContent
                            : viewModel.secretPromptMaskedPreview
                    )
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(p.onSurfaceVariant)
                    .lineLimit(viewModel.secretPromptRevealContent ? 3 : 1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        viewModel.secretPromptRevealContent.toggle()
                    } label: {
                        Image(systemName: viewModel.secretPromptRevealContent ? "eye.slash" : "eye")
                            .font(MD3Typography.supporting)
                            .foregroundStyle(p.primary)
                            .frame(width: 24, height: 24)
                            .background(p.surfaceContainer, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.secretPromptRevealContent ? "隐藏明文" : "临时查看内容")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(p.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(p.outlineVariant, lineWidth: 0.8)
                )

                VStack(spacing: 8) {
                    TextField("标题（可选，如：OpenAI Key / 银行卡号）", text: $viewModel.secretDraftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(p.onSurface)
                        .focused(secretPromptFocus, equals: .title)
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    secretPromptFocus.wrappedValue == .title ? p.primary : p.outlineVariant,
                                    lineWidth: secretPromptFocus.wrappedValue == .title ? 1.4 : 0.8
                                )
                        )

                    TextField("快捷标签（可选，如：oa / cmb）", text: $viewModel.secretDraftKeyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(p.onSurface)
                        .focused(secretPromptFocus, equals: .keyword)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(p.surfaceContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    secretPromptFocus.wrappedValue == .keyword ? p.primary : p.outlineVariant,
                                    lineWidth: secretPromptFocus.wrappedValue == .keyword ? 1.4 : 0.8
                                )
                        )
                }

                Text(viewModel.secretPromptSubtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(p.onSurfaceMuted)
                    .lineSpacing(2)

                HStack(spacing: 8) {
                    MD3KeyHint("↩", "保存")
                    Spacer()
                    Button("取消") {
                        viewModel.cancelClipboardSecretPrompt()
                        onFocusSearchField()
                    }
                    .buttonStyle(MD3OutlinedButtonStyle())

                    Button("加密保存") {
                        viewModel.confirmClipboardSecretPrompt()
                        onFocusSearchField()
                    }
                    .buttonStyle(MD3FilledButtonStyle())
                }
                .padding(.top, 2)
            }
            .padding(18)
            .frame(width: 404)
            .background(p.surfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(p.outlineVariant, lineWidth: 1)
            )
            .shadow(color: p.shadowColor, radius: 18, y: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - MD3 Bottom Bar & Toast

private struct LauncherBottomStatusBar: View {
    @ObservedObject var viewModel: LauncherViewModel
    let onOpenSettings: () -> Void
    let onFocusSearchField: () -> Void
    let p: MD3Palette

    var body: some View {
        HStack(spacing: 14) {
            switch viewModel.mode {
            case .search:
                MD3KeyHint("↩", "打开")
                MD3KeyHint("⌘↩", "Finder")
                MD3KeyHint("Tab", "剪切板")
            case .clipboard:
                if viewModel.isPresentingSecretPrompt {
                    MD3KeyHint("↩", "加密保存")
                    MD3KeyHint("Tab", "切换输入框")
                    MD3KeyHint("Esc", "取消")
                } else if viewModel.isClipboardActionMenuOpen {
                    MD3KeyHint("↑↓", "选择")
                    MD3KeyHint("↩", "执行")
                    MD3KeyHint("Esc", "关闭")
                } else {
                    MD3KeyHint("↩", AppSettingsStore.shared.data.clipboardAutoPaste ? "粘贴" : "复制")
                    MD3KeyHint("⌘P", "置顶")
                    MD3KeyHint("⌥P", "备忘")
                    MD3KeyHint("Tab", "启动器")
                }
            case .chineseNumeral:
                MD3KeyHint("↑↓", "切换格式")
                MD3KeyHint("↩", "复制")
                MD3KeyHint("Esc", "返回")
            case .timeConverter:
                MD3KeyHint("↑↓", "切换格式")
                MD3KeyHint("↩", "复制")
                MD3KeyHint("⌘R", "刷新")
                MD3KeyHint("Esc", "返回")
            case .snippets:
                if viewModel.isEditingSnippet {
                    MD3KeyHint("⌘↩", "保存")
                    MD3KeyHint("Esc", "取消")
                } else {
                    MD3KeyHint("↩", AppSettingsStore.shared.data.clipboardAutoPaste ? "粘贴" : "复制")
                    MD3KeyHint("⌘N", "新建")
                    MD3KeyHint("⌘E", "编辑")
                    MD3KeyHint("⌘P", "置顶")
                }
            }

            Spacer()

            if viewModel.mode == .clipboard && !viewModel.isPresentingSecretPrompt {
                Button {
                    viewModel.toggleClipboardActionMenu()
                    if !viewModel.isClipboardActionMenuOpen {
                        onFocusSearchField()
                    }
                } label: {
                    MD3KeyHint("⌘K", "操作")
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(viewModel.isClipboardActionMenuOpen ? p.primaryContainer : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }

            Button(action: onOpenSettings) {
                MD3KeyHint("⌘,", "设置")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(p.surfaceContainerLow)
    }
}

private struct LauncherToastPill: View {
    let toast: LauncherToast
    let p: MD3Palette

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(iconColor)
            Text(toast.message)
                .font(MD3Typography.control)
                .foregroundStyle(p.onSurface)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(p.surfaceContainerHigh, in: Capsule())
        .overlay(Capsule().strokeBorder(p.outlineVariant, lineWidth: 1))
        .shadow(color: p.shadowColor, radius: 8, y: 3)
    }

    private var iconName: String {
        switch toast.style {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.circle.fill"
        }
    }

    private var iconColor: Color {
        switch toast.style {
        case .success: return p.success
        case .info: return p.primary
        case .warning: return p.warning
        }
    }
}
