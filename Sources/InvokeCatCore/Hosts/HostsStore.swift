import Foundation

public struct HostsStore {
    public enum Change: Sendable {
        case save(HostsGroup)
        case setEnabled(HostsGroup, Bool)
        case delete(HostsGroup)
    }

    private let catalog: URL
    private let hosts: URL
    private let replace: (_ original: Data, _ updated: Data) throws -> Void

    public init(catalog: URL, hosts: URL, replace: @escaping (Data, Data) throws -> Void) {
        self.catalog = catalog
        self.hosts = hosts
        self.replace = replace
    }

    public func load() throws -> [HostsGroup] {
        try load(file: Data(contentsOf: hosts))
    }

    private func load(file: Data) throws -> [HostsGroup] {
        let data: Data
        do {
            data = try Data(contentsOf: catalog)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        var groups = try JSONDecoder().decode([HostsGroup].self, from: data)
        guard Set(groups.map(\.id)).count == groups.count else {
            throw HostsError.invalid("本机 Hosts 配置中包含重复的分组标识。")
        }
        for index in groups.indices {
            do {
                groups[index].isEnabled = try groups[index].range(in: file) != nil
            } catch {
                groups[index].conflict = error.localizedDescription
            }
        }
        return groups
    }

    public func apply(_ change: Change, to snapshot: [HostsGroup]) throws -> [HostsGroup] {
        let file = try Data(contentsOf: hosts)
        var groups = try load(file: file)
        guard groups == snapshot else { throw HostsError.changed }

        var group: HostsGroup
        switch change {
        case .save(let draft):
            group = try draft.validated()
            guard !groups.contains(where: { $0.id != group.id && $0.name == group.name }) else {
                throw HostsError.invalid("已有同名分组，请更换名称。")
            }
        case .setEnabled(let current, let enabled):
            guard groups.contains(current) else { throw HostsError.changed }
            group = enabled ? try current.validated() : current
            group.isEnabled = enabled
        case .delete(let current):
            group = current
            group.isEnabled = false
        }

        let index = groups.firstIndex { $0.id == group.id }
        let previous = index.map { groups[$0] }
        if case .save = change {
            group.isEnabled = previous?.isEnabled ?? false
        }
        if let index {
            if case .delete = change {
                groups.remove(at: index)
            } else {
                groups[index] = group
            }
        } else {
            guard case .save = change else { throw HostsError.changed }
            groups.append(group)
        }

        let updated = try group.updating(file, from: previous)
        if case .setEnabled = change {
            // Toggling never changes the local definitions.
            if updated != file { try replace(file, updated) }
        } else if updated == file {
            try JSONEncoder().encode(groups).write(to: catalog, options: .atomic)
        } else {
            // Stage definitions before asking for authorization. Cancellation leaves both files intact.
            let staged = catalog.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try JSONEncoder().encode(groups).write(to: staged, options: .withoutOverwriting)
            defer { try? FileManager.default.removeItem(at: staged) }
            try replace(file, updated)
            if rename(staged.path, catalog.path) != 0 {
                throw HostsError.invalid("无法保存本机 Hosts 分组，请检查目录权限并刷新系统状态。")
            }
        }
        return groups
    }
}
