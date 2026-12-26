import Foundation

/// Searchable metadata is rebuilt only when application discovery or bindings change.
public struct ShortcutCatalog {
    public struct Application {
        let bundleID: String
        let title: String
        let aliases: [String]

        public init(bundleID: String, title: String, aliases: [String]) {
            self.bundleID = bundleID
            self.title = title
            self.aliases = aliases
        }
    }

    public enum Group: CaseIterable {
        case system, assigned, available
    }

    public struct Section: Identifiable {
        public let id: Group
        public let shortcuts: [GlobalShortcut]
    }

    private struct Candidate {
        let shortcut: GlobalShortcut
        let searchText: String
    }

    private var groups: [Group: [Candidate]] = [:]
    public private(set) var conflicts = Set<HotKeyCombo>()

    public init(configured: [GlobalShortcut], applications: [Application]) {
        let apps = Dictionary(applications.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<GlobalShortcut.Action>()
        var combos = Set<HotKeyCombo>()
        for shortcut in configured {
            guard seen.insert(shortcut.id).inserted else { continue }
            if let combo = shortcut.combo, !combos.insert(combo).inserted {
                conflicts.insert(combo)
            }
            if case .application(let id) = shortcut.id {
                append(shortcut, to: .assigned, app: apps[id])
            } else {
                append(shortcut, to: .system, app: nil)
            }
        }
        for app in applications where !app.bundleID.isEmpty {
            let id = GlobalShortcut.Action.application(app.bundleID)
            guard seen.insert(id).inserted else { continue }
            append(GlobalShortcut(id: id, title: app.title), to: .available, app: app)
        }
    }

    private mutating func append(_ shortcut: GlobalShortcut, to group: Group, app: Application?) {
        var fields = [shortcut.title]
        if let combo = shortcut.combo { fields.append(combo.displayString) }
        if case .application(let id) = shortcut.id {
            fields += [id, "窗口呼出与聚焦"]
            if let app { fields += [app.title] + app.aliases }
        }
        let text = fields.joined(separator: "\n").lowercased(with: .current)
        groups[group, default: []].append(Candidate(shortcut: shortcut, searchText: text))
    }

    public func sections(matching query: String) -> [Section] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "剪贴板", with: "剪切板").lowercased(with: .current)
        return Group.allCases.compactMap { group in
            guard let candidates = groups[group] else { return nil }
            let rows = candidates.compactMap { candidate in
                term.isEmpty || candidate.searchText.contains(term) ? candidate.shortcut : nil
            }
            return rows.isEmpty ? nil : Section(id: group, shortcuts: rows)
        }
    }
}
