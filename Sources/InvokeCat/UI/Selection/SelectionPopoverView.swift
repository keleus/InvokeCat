import AppKit
import InvokeCatCore
import SwiftUI

/// Reliable AppKit NSTrackingArea hover sensor that works even on non-activating floating panels.
private struct AlwaysActiveHoverSensor: NSViewRepresentable {
    var onHoverChanged: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onHoverChanged = onHoverChanged
        return view
    }

    func updateNSView(_ nsView: TrackingNSView, context: Context) {
        nsView.onHoverChanged = onHoverChanged
    }

    final class TrackingNSView: NSView {
        var onHoverChanged: ((Bool) -> Void)?
        private var trackingArea: NSTrackingArea?

        override var isOpaque: Bool { false }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            onHoverChanged?(true)
        }

        override func mouseExited(with event: NSEvent) {
            onHoverChanged?(false)
        }
    }
}

/// Material Design 3 Mini-FAB (30×30 crisp solid circle with Google Blue tonal icon & optical centering).
struct SelectionCircleButtonView: View {
    let hasDecode: Bool
    let isForeignLanguage: Bool
    let hoverToTrigger: Bool
    let onTrigger: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        let p = MD3Palette(colorScheme)
        Button(action: {
            hoverTask?.cancel()
            onTrigger()
        }) {
            Image(systemName: iconName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isHovered ? p.onPrimaryContainer : p.primary)
                .frame(width: 30, height: 30, alignment: .center)
                .background(
                    Circle()
                        .fill(isHovered ? p.primaryContainer : p.surfaceContainerLowest)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: 30, height: 30, alignment: .center)
        .background(
            AlwaysActiveHoverSensor { hovering in
                isHovered = hovering
                hoverTask?.cancel()
                if hovering && hoverToTrigger {
                    hoverTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        guard !Task.isCancelled else { return }
                        onTrigger()
                    }
                }
            }
            .frame(width: 30, height: 30)
        )
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onDisappear {
            hoverTask?.cancel()
        }
    }

    private var iconName: String {
        if hasDecode { return "curlybraces" }
        if isForeignLanguage { return "globe" }
        return "sparkle"
    }
}

private enum SelectionPopoverLayout {
    static let horizontalInset: CGFloat = 16
    static let trailingAccessorySize: CGFloat = 24
    static let trailingAccessorySpacing: CGFloat = 8
}

struct SelectionPopoverView: View {
    @ObservedObject var viewModel: SelectionActionViewModel
    var width: CGFloat = 480
    var scrollMaxHeight: CGFloat = 520
    let onDismiss: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = MD3Palette(colorScheme)
        let isSingleRow = viewModel.rows.count == 1
        VStack(spacing: 0) {
            headerBar(p)

            // Compact inline channel pills when multiple translation channels are enabled
            if viewModel.translationTriggered && !viewModel.isInSubmenu && viewModel.availableChannels.count > 1 {
                channelSwitcherBar(p)
            }

            MD3Divider()

            if viewModel.rows.isEmpty {
                Text("当前文本与目标语言相同，可点击右上角「翻译」或下方编码工具")
                    .font(.system(size: 12))
                    .foregroundStyle(p.onSurfaceMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
                    .padding(.vertical, 14)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(viewModel.rows.enumerated()), id: \.element.id) { index, row in
                                SelectionRowItem(
                                    row: row,
                                    isSelected: index == viewModel.currentSelectedIndex,
                                    isSingleRow: isSingleRow,
                                    isCopied: viewModel.copiedRowID == row.id,
                                    p: p,
                                    onPrimaryAction: {
                                        viewModel.currentSelectedIndex = index
                                        if row.id == .actionAISummary {
                                            viewModel.triggerAISummary()
                                        } else if row.id == .actionManualTranslate {
                                            viewModel.triggerManualTranslation()
                                        } else if row.opensSubmenu {
                                            viewModel.enterSubmenu(for: row)
                                        } else if viewModel.copyRow(row) {
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                                                onDismiss()
                                            }
                                        }
                                    },
                                    onOpenSubmenu: {
                                        viewModel.currentSelectedIndex = index
                                        viewModel.enterSubmenu(for: row)
                                    }
                                )
                                .id(row.id)
                                .onHover { hovering in
                                    if hovering && row.isCompactAction {
                                        viewModel.currentSelectedIndex = index
                                    }
                                }

                                if index < viewModel.rows.count - 1 {
                                    MD3Divider()
                                        .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollContentBackground(.hidden)
                    .onChange(of: viewModel.currentSelectedIndex) { _, newIdx in
                        let current = viewModel.rows
                        if current.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(current[newIdx].id, anchor: .center)
                            }
                        }
                    }
                    .onChange(of: viewModel.submenuStack.count) { _, _ in
                        if let first = viewModel.rows.first {
                            proxy.scrollTo(first.id, anchor: .top)
                        }
                    }
                }
                .frame(maxHeight: scrollMaxHeight)
            }

            MD3Divider()
            footerBar(p)
        }
        .frame(width: width)
        .background(p.surfaceContainerLowest)
    }

    private func channelSwitcherBar(_ p: MD3Palette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(viewModel.availableChannels) { ch in
                    let active = ch.id == viewModel.activeChannelID
                    Button {
                        viewModel.switchToChannel(ch.id)
                    } label: {
                        Text(ch.name)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? p.onPrimaryContainer : p.onSurfaceVariant)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(active ? p.primaryContainer : p.surfaceContainer)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
            .padding(.bottom, 8)
        }
        .background(p.surfaceContainerLowest)
    }

    private func headerBar(_ p: MD3Palette) -> some View {
        HStack(spacing: SelectionPopoverLayout.trailingAccessorySpacing) {
            if let page = viewModel.currentSubmenuPage {
                Button {
                    viewModel.popSubmenu()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(p.onPrimaryContainer)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(p.primaryContainer, in: Capsule())
                }
                .buttonStyle(.plain)

                Text(page.sourceLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.onSurfaceVariant)

                Text(page.inputText.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(p.onSurface)

                Spacer(minLength: 4)
            } else {
                if viewModel.canReturnToActionMenu {
                    Button {
                        viewModel.returnToActionMenu()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("菜单")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(p.onPrimaryContainer)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(p.primaryContainer, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text(viewModel.sourceText.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(p.onSurface)

                Spacer(minLength: 4)

                if let lang = viewModel.languageResult, viewModel.translationTriggered || viewModel.isForeignLanguage {
                    MD3ChipBadge(
                        text: "\(LanguageDetector.displayName(for: lang.detectedCode)) → \(LanguageDetector.displayName(for: lang.targetCode))"
                    )
                }

                if !viewModel.translationTriggered && !viewModel.isShowingActionMenu && viewModel.hasAnyConfiguredTranslationChannel {
                    Button("翻译") {
                        viewModel.triggerManualTranslation()
                    }
                    .buttonStyle(MD3TonalButtonStyle())
                }
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(p.onSurfaceMuted)
                    .frame(
                        width: SelectionPopoverLayout.trailingAccessorySize,
                        height: SelectionPopoverLayout.trailingAccessorySize
                    )
                    .background(p.surfaceContainer, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
        .frame(height: 40)
        .background(p.surfaceContainerLowest)
    }

    private func footerBar(_ p: MD3Palette) -> some View {
        HStack(spacing: SelectionPopoverLayout.trailingAccessorySpacing) {
            if viewModel.rows.count > 1 {
                MD3KeyHint("↑↓", "选择")
            }
            MD3KeyHint("↩", viewModel.isShowingActionMenu ? "执行" : "复制")
            if viewModel.translationTriggered && !viewModel.isInSubmenu && viewModel.availableChannels.count > 1 {
                MD3KeyHint("Tab", "渠道")
            }
            if viewModel.isInSubmenu {
                MD3KeyHint("→", "继续")
                MD3KeyHint("←", "返回")
            } else if viewModel.canReturnToActionMenu {
                MD3KeyHint("←", "返回菜单")
            }

            Spacer(minLength: 4)

            if !viewModel.isInSubmenu && !viewModel.isShowingActionMenu {
                Button {
                    if viewModel.copySourceAsBase64() {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            onDismiss()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.didCopyBase64Shortcut ? "checkmark.circle.fill" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(viewModel.didCopyBase64Shortcut ? "已复制 Base64" : "复制 Base64")
                            .font(.system(size: 10.5, weight: .medium))
                            .fixedSize()
                    }
                    .foregroundStyle(viewModel.didCopyBase64Shortcut ? p.success : p.onSurfaceVariant)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(viewModel.didCopyBase64Shortcut ? p.successContainer.opacity(0.8) : p.surfaceContainer)
                    )
                }
                .buttonStyle(.plain)
                .help("将选中文本编码为 Base64 并复制")

                Button {
                    viewModel.openTransformsForSource()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "curlybraces")
                            .font(.system(size: 10, weight: .semibold))
                        Text("其他编码")
                            .font(.system(size: 10.5, weight: .medium))
                            .fixedSize()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(p.onSurfaceVariant)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(p.surfaceContainer)
                    )
                }
                .buttonStyle(.plain)
                .help("展开 URL / Unicode / HTML / Hex / JSON / 时间戳 / Hash 等编解码 (→)")
            }

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
                    .foregroundStyle(p.onSurfaceMuted)
                    .frame(
                        width: SelectionPopoverLayout.trailingAccessorySize,
                        height: SelectionPopoverLayout.trailingAccessorySize
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("偏好设置")
        }
        .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
        .frame(height: 34)
        .background(p.surfaceContainerLow)
    }
}

private struct SelectionRowItem: View {
    let row: SelectionActionRow
    let isSelected: Bool
    let isSingleRow: Bool
    let isCopied: Bool
    let p: MD3Palette
    let onPrimaryAction: () -> Void
    let onOpenSubmenu: () -> Void

    @State private var isSubmenuButtonHovered = false

    private var highlightMultiRow: Bool {
        !isSingleRow && isSelected
    }

    private var hasSecondarySubmenuButton: Bool {
        row.allowsSubmenu && !row.opensSubmenu && row.copyValue != nil
    }

    var body: some View {
        if row.isCompactAction {
            compactActionBody
        } else {
            standardRowBody
        }
    }

    private func trailingChevronIndicator(highlighted: Bool, hovered: Bool = false) -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(highlighted || hovered ? p.primary : p.onSurfaceMuted)
            .frame(
                width: SelectionPopoverLayout.trailingAccessorySize,
                height: SelectionPopoverLayout.trailingAccessorySize
            )
            .background(
                hovered ? p.surfaceContainerLowest.opacity(0.8) : Color.clear,
                in: Circle()
            )
            .contentShape(Circle())
    }

    private var compactActionBody: some View {
        HStack(spacing: SelectionPopoverLayout.trailingAccessorySpacing) {
            Button(action: onPrimaryAction) {
                HStack(spacing: 0) {
                    if let iconName = row.iconName {
                        Image(systemName: iconName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isSelected ? p.primary : p.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                            .background(
                                Circle()
                                    .fill(isSelected ? p.primaryContainer : p.surfaceContainer)
                            )
                            .padding(.trailing, 10)
                    }

                    Text(row.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? p.onSecondaryContainer : p.onSurface)
                        .lineLimit(1)
                        .layoutPriority(1)

                    Spacer(minLength: 10)

                    if isCopied {
                        Label("已复制", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(p.success)
                            .fixedSize()
                    } else if let subtitle = row.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11, design: row.id == .copyAsBase64 ? .monospaced : .default))
                            .foregroundStyle(p.onSurfaceMuted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    if !hasSecondarySubmenuButton {
                        trailingChevronIndicator(highlighted: isSelected)
                            .padding(.leading, SelectionPopoverLayout.trailingAccessorySpacing)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if hasSecondarySubmenuButton {
                Button(action: onOpenSubmenu) {
                    trailingChevronIndicator(highlighted: isSelected, hovered: isSubmenuButtonHovered)
                }
                .buttonStyle(.plain)
                .onHover { isSubmenuButtonHovered = $0 }
                .help("继续编解码 (→)")
            }
        }
        .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? p.secondaryContainer.opacity(0.55) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(p.primary)
                    .frame(width: 3)
            }
        }
    }

    private var standardRowBody: some View {
        HStack(spacing: SelectionPopoverLayout.trailingAccessorySpacing) {
            Button(action: onPrimaryAction) {
                HStack(spacing: SelectionPopoverLayout.trailingAccessorySpacing) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(rowHeaderLabel)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(highlightMultiRow ? p.primary : p.onSurfaceMuted)

                            if let phonetic = row.phonetic, !phonetic.isEmpty {
                                Text(phonetic)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(p.onSurfaceMuted)
                                    .lineLimit(1)
                            }

                            Spacer()

                            if row.isLoading {
                                ProgressView()
                                    .controlSize(.mini)
                            } else if isCopied {
                                Label("已复制", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(p.success)
                            } else if let subtitle = row.subtitle, !row.isError {
                                Text(subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(p.onSurfaceMuted)
                            }
                        }

                        if !row.content.isEmpty {
                            Text(row.content)
                                .font(usesMonospaceContent
                                      ? .system(size: 12, design: .monospaced)
                                      : .system(size: isSingleRow ? 13.5 : 13))
                                .lineSpacing(isSingleRow ? 3.5 : 2.5)
                                .foregroundStyle(
                                    row.isError
                                        ? p.error
                                        : (row.opensSubmenu ? p.onSurfaceVariant : (highlightMultiRow ? p.onSecondaryContainer : p.onSurface))
                                )
                                .lineLimit(contentLineLimit)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if !row.dictionaryEntries.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(row.dictionaryEntries.enumerated()), id: \.offset) { _, entry in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(entry.partOfSpeech)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(p.onSurfaceMuted)
                                            .frame(minWidth: 28, alignment: .leading)
                                        Text(entry.terms.joined(separator: "；"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(p.onSurfaceVariant)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }
                    }

                    if row.opensSubmenu {
                        trailingChevronIndicator(highlighted: highlightMultiRow)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Only show secondary-encode button on decode/transform rows (NEVER on translation results!)
            if hasSecondarySubmenuButton {
                Button(action: onOpenSubmenu) {
                    trailingChevronIndicator(highlighted: highlightMultiRow, hovered: isSubmenuButtonHovered)
                }
                .buttonStyle(.plain)
                .onHover { isSubmenuButtonHovered = $0 }
                .help("继续编解码 (→)")
            }
        }
        .padding(.horizontal, SelectionPopoverLayout.horizontalInset)
        .padding(.vertical, isSingleRow ? 14 : 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlightMultiRow ? p.secondaryContainer.opacity(0.55) : Color.clear)
        .overlay(alignment: .leading) {
            if highlightMultiRow {
                Rectangle()
                    .fill(p.primary)
                    .frame(width: 3)
            }
        }
    }

    private var rowHeaderLabel: String {
        switch row.id {
        case .autoDecode:
            return "\(row.badge) · \(row.title)"
        case .translation, .aiSummary, .actionAISummary, .actionManualTranslate, .copyAsBase64, .openMoreTransforms:
            return row.title
        case .submenuTransform:
            return "\(row.badge) · \(row.title)"
        }
    }

    private var usesMonospaceContent: Bool {
        switch row.id {
        case .copyAsBase64, .submenuTransform, .autoDecode(.jwtDecode), .autoDecode(.hexDecode):
            return true
        default:
            return false
        }
    }

    /// Full expansion by default (`nil`) for all translations and decoded results — no `...` truncation!
    private var contentLineLimit: Int? {
        switch row.id {
        case .openMoreTransforms:
            return 2
        case .copyAsBase64, .submenuTransform:
            return 4
        default:
            return nil
        }
    }
}
