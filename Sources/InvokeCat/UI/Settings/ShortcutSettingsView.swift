import AppKit
import InvokeCatCore
import SwiftUI

struct ShortcutSettingsView: View {
    @ObservedObject var store: AppSettingsStore
    @ObservedObject var appSearch: AppSearchService
    let p: MD3Palette
    let showSelection: () -> Void
    let onHotKeysChanged: () -> Void

    @StateObject private var recorder = HotKeyRecorder()
    @State private var query = ""
    @State private var warning: String?

    @State private var catalog = ShortcutCatalog(configured: [], applications: [])
    @State private var sections: [ShortcutCatalog.Section] = []
    @State private var apps: [String: AppEntry] = [:]
    @State private var showAvailable = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                TextField("搜索操作、应用或快捷键", text: $query)
                    .textFieldStyle(.plain)
                    .foregroundStyle(p.onSurface)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .help("清除搜索")
                }
            }
            .foregroundStyle(p.onSurfaceMuted)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(p.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(p.outlineVariant) }
            .simultaneousGesture(TapGesture().onEnded { recorder.stop() })

            if let warning {
                Text(warning).font(MD3Typography.supporting).foregroundStyle(p.warning)
            } else {
                Text(recorder.action == nil
                     ? "应用快捷键可启动或聚焦窗口，再按一次隐藏前台应用。"
                     : "按下带修饰键的组合键，按 Esc 取消录制。")
                    .font(MD3Typography.supporting)
                    .foregroundStyle(p.onSurfaceMuted)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 1).id("top")
                        ForEach(sections) { section in
                            sectionHeader(section)
                            if section.id != .available || showAvailable || !query.isEmpty {
                                ForEach(section.shortcuts) { shortcut in
                                    row(shortcut, conflict: shortcut.combo.map(catalog.conflicts.contains) ?? false)
                                        .overlay(alignment: .top) {
                                            if shortcut.id != section.shortcuts.first?.id {
                                                MD3Divider().padding(.horizontal, 12)
                                            }
                                        }
                                }
                            }
                        }
                    }
                    .background(p.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: 14))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(p.outlineVariant) }
                }
                .overlay {
                    if sections.isEmpty {
                        ContentUnavailableView("未找到匹配的操作或应用", systemImage: "magnifyingglass")
                    }
                }
                .onChange(of: query) { _, value in
                    recorder.stop()
                    warning = nil
                    sections = catalog.sections(matching: value)
                    proxy.scrollTo("top", anchor: .top)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .onAppear { appSearch.refreshIfNeeded() }
        .onReceive(appSearch.$apps) { entries in
            apps = Dictionary(entries.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
            rebuildCatalog(entries)
        }
        .onChange(of: store.data.configuredShortcuts) { _, _ in rebuildCatalog(appSearch.apps) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            recorder.stop()
        }
        .onDisappear { recorder.stop() }
    }

    private func rebuildCatalog(_ entries: [AppEntry]) {
        let applications = entries.compactMap { app -> ShortcutCatalog.Application? in
            guard app.bundleID != Bundle.main.bundleIdentifier else { return nil }
            return .init(bundleID: app.bundleID, title: app.displayName,
                         aliases: [app.name, app.pinyinInitials, app.pinyinFull])
        }
        let updated = ShortcutCatalog(configured: store.data.configuredShortcuts, applications: applications)
        catalog = updated
        sections = updated.sections(matching: query)
    }

    private func sectionHeader(_ section: ShortcutCatalog.Section) -> some View {
        let title: String = switch section.id {
        case .system: "系统功能"
        case .assigned: "已绑定应用"
        case .available: "其他应用"
        }
        let collapsible = section.id == .available && query.isEmpty
        return HStack(spacing: 6) {
            if collapsible {
                Button {
                    recorder.stop()
                    showAvailable.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showAvailable ? "chevron.down" : "chevron.right")
                            .frame(width: 12)
                        Text(title)
                    }
                }
                .buttonStyle(.plain)
                .help(showAvailable ? "收起其他应用" : "展开其他应用")
            } else {
                Text(title)
            }
            Text("\(section.shortcuts.count)").foregroundStyle(p.onSurfaceMuted)
            Spacer()
        }
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(p.onSurfaceVariant)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(p.surfaceContainerLow)
    }

    private func row(_ shortcut: GlobalShortcut, conflict: Bool) -> some View {
        let recording = recorder.action == shortcut.id
        return HStack(spacing: 10) {
            icon(shortcut.id)
                .font(.system(size: 16))
                .foregroundStyle(p.primary)
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(shortcut.title)
                    .font(MD3Typography.rowTitle)
                    .foregroundStyle(p.onSurface)
                    .lineLimit(1)
                if conflict {
                    Text("快捷键重复，请重新录制").foregroundStyle(p.warning)
                } else if shortcut.id == .selection {
                    Button {
                        showSelection()
                    } label: {
                        let active = store.data.selectionEnabled && store.data.resolvedTriggerMode == .hotKey
                        Text(active ? "已启用 · 划词设置 ↗" : "未启用 · 前往划词设置 ↗")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.primary)
                }
            }
            .font(MD3Typography.caption)

            Spacer(minLength: 0)
            HotKeyRecorderButton(combo: shortcut.combo, isRecording: recording) {
                warning = nil
                if recording {
                    recorder.stop()
                } else {
                    recorder.start(shortcut, restore: onHotKeysChanged) { combo in
                        assign(combo, to: shortcut)
                    }
                }
            }
            .accessibilityLabel("\(shortcut.title)快捷键")
            .onDisappear {
                if recorder.action == shortcut.id { recorder.stop() }
            }

            Group {
                if shortcut.combo != shortcut.defaultCombo {
                    Button {
                        recorder.stop()
                        warning = nil
                        assign(nil, to: shortcut)
                        onHotKeysChanged()
                    } label: {
                        Image(systemName: shortcut.defaultCombo == nil ? "minus.circle" : "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.onSurfaceMuted)
                    .help(shortcut.defaultCombo == nil ? "移除快捷键" : "恢复默认快捷键")
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(width: 18)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: shortcut.id == .selection || conflict ? 52 : 44)
        .modifier(MD3RowBackground(p: p, isSelected: recording, radius: 8))
    }

    @ViewBuilder
    private func icon(_ action: GlobalShortcut.Action) -> some View {
        switch action {
        case .launcher: Image(systemName: "magnifyingglass")
        case .clipboard: Image(systemName: "clipboard")
        case .selection: Image(systemName: "cursorarrow.click.2")
        case .application(let bundleID):
            if let entry = apps[bundleID] {
                Image(nsImage: appSearch.icon(for: entry)).resizable().scaledToFit().help(bundleID)
            } else {
                Image(systemName: "app.dashed").help(bundleID)
            }
        }
    }

    private func assign(_ combo: HotKeyCombo?, to shortcut: GlobalShortcut) {
        do {
            var data = store.data
            try data.setShortcut(shortcut, combo: combo)
            store.data = data
        } catch {
            switch error {
            case .conflict(let owner):
                let key = (combo ?? shortcut.defaultCombo)?.displayString ?? "该快捷键"
                warning = "\(key) 已用于「\(owner)」，请选择其他快捷键。"
            case .applicationLimit:
                warning = "最多可为 \(AppSettingsData.appFocusLimit) 个应用设置快捷键，请先移除一个。"
            }
        }
    }
}
