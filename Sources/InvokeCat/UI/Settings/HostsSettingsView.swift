import InvokeCatCore
import SwiftUI

struct HostsSettingsView: View {
    let p: MD3Palette
    @ObservedObject private var manager = HostsManager.shared
    @State private var draft: HostsGroup?
    @State private var deleting: HostsGroup?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("已启用 \(manager.groups.filter(\.isEnabled).count) / \(manager.groups.count) 组")
                    .font(MD3Typography.rowTitle)
                    .foregroundStyle(p.onSurface)
                Spacer()
                if manager.isBusy {
                    ProgressView().controlSize(.small)
                }
                Button { manager.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("重新读取本机配置和 /etc/hosts")
                    .accessibilityLabel("刷新 Hosts")
                    .buttonStyle(MD3OutlinedButtonStyle())
                Button { draft = HostsGroup() } label: { Label("添加分组", systemImage: "plus") }
                    .buttonStyle(MD3FilledButtonStyle())
            }

            if let error = manager.error {
                Text(error).font(MD3Typography.supporting).foregroundStyle(p.error)
            }

            if manager.groups.isEmpty {
                ContentUnavailableView("还没有 Hosts 分组", systemImage: "network", description:
                    Text("按项目或环境添加映射，保存后打开分组开关即可生效。"))
                    .frame(minHeight: 180)
            } else {
                MD3SettingsCard(title: "本机分组", p: p) {
                    ForEach(manager.groups) { group in
                        if group.id != manager.groups.first?.id { MD3Divider() }
                        groupRow(group)
                    }
                }
            }

            Text("分组仅保存在本机。关闭会保留分组，并从系统文件中移除该组映射。退出 InvokeCat 后，已启用的映射仍然生效。")
                .font(MD3Typography.supporting)
                .foregroundStyle(p.onSurfaceMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(manager.isBusy)
        .onAppear { manager.refresh() }
        .sheet(item: $draft, onDismiss: { manager.refresh() }) { group in
            HostsEditor(group: group, isNew: !manager.groups.contains { $0.id == group.id }, p: p)
        }
        .alert("删除 Hosts 分组？", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { group in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task { await manager.apply(.delete(group)) }
            }
        } message: { group in
            Text(group.isEnabled
                 ? "将从 /etc/hosts 移除「\(group.name)」的映射，并删除本机分组。此操作无法撤销。"
                 : "将删除本机分组「\(group.name)」。此操作无法撤销。")
        }
    }

    private func groupRow(_ group: HostsGroup) -> some View {
        let entries = group.content.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(group.name)
                            .font(MD3Typography.rowTitle)
                            .foregroundStyle(p.onSurface)
                            .lineLimit(1)
                        Text("\(entries.count) 条映射")
                            .font(MD3Typography.caption)
                            .foregroundStyle(p.onSurfaceMuted)
                            .fixedSize()
                    }
                    Text(entries.first ?? "")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(p.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Button { draft = group } label: { Image(systemName: "pencil") }
                    .help("编辑分组")
                    .accessibilityLabel("编辑 \(group.name)")
                Button(role: .destructive) { deleting = group } label: {
                    Image(systemName: "trash").foregroundStyle(p.error)
                }
                .help("删除分组")
                .accessibilityLabel("删除 \(group.name)")
                .disabled(group.conflict != nil)
                Toggle("启用 \(group.name)", isOn: Binding(
                    get: { group.isEnabled },
                    set: { enabled in Task { await manager.apply(.setEnabled(group, enabled)) } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(p.primary)
                .disabled(group.conflict != nil)
            }
            .buttonStyle(.borderless)
            if let conflict = group.conflict {
                Text(conflict).font(MD3Typography.caption).foregroundStyle(p.warning).textSelection(.enabled)
            }
        }
    }
}

private struct HostsEditor: View {
    @State var group: HostsGroup
    let isNew: Bool
    let p: MD3Palette
    @ObservedObject private var manager = HostsManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "添加 Hosts 分组" : "编辑 Hosts 分组")
                .font(.headline)
            TextField("分组名称，例如「测试环境」", text: $group.name)
                .textFieldStyle(.roundedBorder)
            Text("每行一条映射，支持 IPv4、IPv6、多个主机名和 # 注释。")
                .font(MD3Typography.supporting)
                .foregroundStyle(p.onSurfaceVariant)
            TextEditor(text: $group.content)
                .font(.system(size: 13, design: .monospaced))
                .disableAutocorrection(true)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 195)
                .background(p.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(p.outlineVariant) }
                .accessibilityLabel("Hosts 映射")
            Text("示例  127.0.0.1  api.test  web.test")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(p.onSurfaceMuted)
            if let message = group.conflict ?? error {
                Text(message).font(MD3Typography.supporting).foregroundStyle(p.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if manager.isBusy { ProgressView().controlSize(.small) }
                Text(group.conflict != nil ? "本机分组内容" : group.isEnabled ? "修改映射需要管理员授权" : "仅保存到本机，暂不启用")
                    .font(MD3Typography.caption)
                    .foregroundStyle(p.onSurfaceMuted)
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(MD3OutlinedButtonStyle())
                Button(group.isEnabled ? "保存并应用" : "保存") {
                    Task {
                        if await manager.apply(.save(group)) {
                            dismiss()
                        } else {
                            error = manager.error
                        }
                    }
                }
                .buttonStyle(MD3FilledButtonStyle())
                .keyboardShortcut("s", modifiers: .command)
                .disabled(group.conflict != nil)
            }
        }
        .padding(22)
        .frame(width: 475)
        .foregroundStyle(p.onSurface)
        .background(p.surface)
        .disabled(manager.isBusy)
        .interactiveDismissDisabled(manager.isBusy)
    }
}
