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

    var body: some View {
        let configured = store.data.configuredShortcuts
        let apps = Dictionary(appSearch.apps.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = filteredRows(configured, apps: apps)
        let conflicts = Dictionary(grouping: configured, by: \.combo).filter { $0.value.count > 1 }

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
                Text(warning).font(.system(size: 11.5)).foregroundStyle(p.warning)
            } else {
                Text(recorder.action == nil
                     ? "应用快捷键可启动或聚焦窗口，再按一次隐藏前台应用。"
                     : "按下带修饰键的组合键，按 Esc 取消录制。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.onSurfaceMuted)
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { shortcut in
                        row(shortcut, apps: apps, conflict: conflicts[shortcut.combo] != nil)
                            .overlay(alignment: .top) {
                                if shortcut.id != rows.first?.id {
                                    MD3Divider().padding(.horizontal, 12)
                                }
                            }
                    }
                }
                .background(p.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(p.outlineVariant) }
            }
            .id(query)
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView("未找到匹配的操作或应用", systemImage: "magnifyingglass")
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .onAppear { appSearch.refreshIfNeeded() }
        .onChange(of: query) { _, _ in warning = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            recorder.stop()
        }
        .onDisappear { recorder.stop() }
    }

    private func filteredRows(_ configured: [GlobalShortcut], apps: [String: AppEntry]) -> [GlobalShortcut] {
        var rows = configured
        var seen = Set(configured.map(\.id))
        for app in appSearch.apps {
            let id = GlobalShortcut.Action.application(app.bundleID)
            guard !app.bundleID.isEmpty, app.bundleID != Bundle.main.bundleIdentifier,
                  seen.insert(id).inserted else { continue }
            rows.append(GlobalShortcut(id: id, title: app.displayName))
        }

        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "剪贴板", with: "剪切板")
        guard !search.isEmpty else { return rows }
        return rows.filter { shortcut in
            if shortcut.title.localizedCaseInsensitiveContains(search)
                || shortcut.combo?.displayString.localizedCaseInsensitiveContains(search) == true { return true }
            guard case .application(let bundleID) = shortcut.id else { return false }
            let app = apps[bundleID]
            return [bundleID, "窗口呼出与聚焦", app?.name, app?.displayName, app?.pinyinInitials, app?.pinyinFull]
                .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    private func row(_ shortcut: GlobalShortcut, apps: [String: AppEntry], conflict: Bool) -> some View {
        let recording = recorder.action == shortcut.id
        return HStack(spacing: 10) {
            icon(shortcut.id, apps: apps)
                .font(.system(size: 16))
                .foregroundStyle(p.primary)
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(shortcut.title)
                    .font(.system(size: 12.5, weight: .medium))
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
                } else if case .application(let bundleID) = shortcut.id {
                    Text("窗口呼出与聚焦").foregroundStyle(p.onSurfaceMuted).help(bundleID)
                }
            }
            .font(.system(size: 11))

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
        .frame(minHeight: 52)
    }

    @ViewBuilder
    private func icon(_ action: GlobalShortcut.Action, apps: [String: AppEntry]) -> some View {
        switch action {
        case .launcher: Image(systemName: "magnifyingglass")
        case .clipboard: Image(systemName: "clipboard")
        case .selection: Image(systemName: "cursorarrow.click.2")
        case .application(let bundleID):
            if let entry = apps[bundleID] {
                Image(nsImage: appSearch.icon(for: entry)).resizable().scaledToFit()
            } else {
                Image(systemName: "app.dashed")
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
