import AppKit
import Foundation
import InvokeCatCore

struct AppEntry: Identifiable, Hashable {
    let id: String // path
    let name: String
    let localizedName: String
    let bundleID: String
    let path: String
    let pinyinIndex: PinyinIndex
    let pinyinFull: String
    let pinyinInitials: String
    let acronym: String

    var displayName: String {
        localizedName.isEmpty ? name : localizedName
    }
}

final class AppSearchService: ObservableObject {
    static let shared = AppSearchService()

    @Published private(set) var apps: [AppEntry] = []
    private var iconCache: [String: NSImage] = [:]
    private let queue = DispatchQueue(label: "com.invokecat.appsearch", qos: .userInitiated)

    private init() {
        refresh()
    }

    func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let discovered = self.scanApplications()
            DispatchQueue.main.async {
                self.apps = discovered
            }
        }
    }

    /// Returns matching apps with their raw fuzzy match scores (without usage boost, so callers can rank uniformly with built-in features).
    func searchWithScores(query: String) -> [(entry: AppEntry, matchScore: Int)] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return apps.map { ($0, 0) }
        }

        var scored: [(entry: AppEntry, matchScore: Int)] = []
        for app in apps {
            var best: Int?

            func consider(_ score: Int?) {
                guard let s = score else { return }
                if best == nil || s > best! {
                    best = s
                }
            }

            // 1. Direct contiguous match on localized display name & raw app name
            consider(FuzzyMatcher.contiguousScore(query: trimmed, candidate: app.displayName))
            if app.name != app.displayName {
                consider(FuzzyMatcher.contiguousScore(query: trimmed, candidate: app.name))
            }

            // 2. Contiguous Chinese Pinyin / initials / hybrid match (polyphone & ü/v aware)
            if app.pinyinIndex.hasCJK {
                consider(PinyinEngine.match(query: trimmed, in: app.pinyinIndex)?.score)
            }

            // 3. English acronym (e.g. "vsc" -> "Visual Studio Code")
            if !app.acronym.isEmpty {
                if let acronymScore = FuzzyMatcher.contiguousScore(query: trimmed, candidate: app.acronym) {
                    consider(acronymScore - 150)
                }
            }

            // 4. Contiguous-only bundle ID match (avoid noisy subsequence matches on bundle IDs)
            if !app.bundleID.isEmpty,
               let bundleScore = FuzzyMatcher.contiguousScore(query: trimmed, candidate: app.bundleID) {
                consider(bundleScore - 180)
            }

            // 5. Fallback: English subsequence match on display/raw name only (e.g. "sfr" -> "Safari")
            if best == nil {
                if let sub = FuzzyMatcher.score(query: trimmed, candidate: app.displayName) {
                    consider(sub)
                }
                if app.name != app.displayName,
                   let sub = FuzzyMatcher.score(query: trimmed, candidate: app.name) {
                    consider(sub)
                }
            }

            if let matchScore = best {
                scored.append((app, matchScore))
            }
        }
        return scored
    }

    func search(query: String, limit: Int = 20) -> [AppEntry] {
        let now = Date()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return apps
                .sorted { lhs, rhs in
                    let lu = LauncherUsageStore.shared.frecencyScore(for: "app:\(lhs.id)", now: now)
                    let ru = LauncherUsageStore.shared.frecencyScore(for: "app:\(rhs.id)", now: now)
                    if lu != ru { return lu > ru }
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }
                .prefix(limit)
                .map { $0 }
        }

        return searchWithScores(query: trimmed)
            .map { (entry: $0.entry, score: $0.matchScore + LauncherUsageStore.shared.searchBoost(for: "app:\($0.entry.id)", now: now)) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.entry.displayName.localizedCaseInsensitiveCompare(rhs.entry.displayName) == .orderedAscending
            }
            .prefix(limit)
            .map { $0.entry }
    }

    func icon(for app: AppEntry) -> NSImage {
        if let cached = iconCache[app.path] {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: app.path)
        img.size = NSSize(width: 32, height: 32)
        iconCache[app.path] = img
        return img
    }

    func launch(_ app: AppEntry) {
        LauncherUsageStore.shared.recordUsage(for: "app:\(app.id)")

        let url = URL(fileURLWithPath: app.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                NSLog("[InvokeCat] Failed to launch \(app.path): \(error)")
            }
        }
    }

    func revealInFinder(_ app: AppEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
    }

    private func scanApplications() -> [AppEntry] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            homeApps,
            "/System/Library/CoreServices/Applications"
        ]

        var seenPaths = Set<String>()
        var results: [AppEntry] = []

        func scanDirectory(_ dirPath: String, depth: Int) {
            guard depth <= 2,
                  let items = try? fm.contentsOfDirectory(atPath: dirPath) else { return }

            for item in items {
                if item.hasPrefix(".") { continue }
                let fullPath = (dirPath as NSString).appendingPathComponent(item)
                if item.hasSuffix(".app") {
                    let canonical = URL(fileURLWithPath: fullPath).resolvingSymlinksInPath().path
                    guard !seenPaths.contains(canonical) else { continue }
                    seenPaths.insert(canonical)

                    let rawName = (item as NSString).deletingPathExtension
                    let displayName = fm.displayName(atPath: fullPath)
                        .replacingOccurrences(of: ".app", with: "")
                    let bundle = Bundle(path: fullPath)
                    let bundleID = bundle?.bundleIdentifier ?? ""
                    let pinyinIndex = PinyinIndex(text: displayName)
                    let acronym = FuzzyMatcher.acronym(for: rawName)

                    results.append(AppEntry(
                        id: fullPath,
                        name: rawName,
                        localizedName: displayName,
                        bundleID: bundleID,
                        path: fullPath,
                        pinyinIndex: pinyinIndex,
                        pinyinFull: pinyinIndex.fullPinyin,
                        pinyinInitials: pinyinIndex.initials,
                        acronym: acronym
                    ))
                } else if depth < 2 {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                        scanDirectory(fullPath, depth: depth + 1)
                    }
                }
            }
        }

        for root in searchRoots {
            scanDirectory(root, depth: 0)
        }

        // Also include Finder explicitly
        let finderPath = "/System/Library/CoreServices/Finder.app"
        if !seenPaths.contains(finderPath), fm.fileExists(atPath: finderPath) {
            let displayName = fm.displayName(atPath: finderPath).replacingOccurrences(of: ".app", with: "")
            let pinyinIndex = PinyinIndex(text: displayName)
            results.append(AppEntry(
                id: finderPath,
                name: "Finder",
                localizedName: displayName,
                bundleID: "com.apple.finder",
                path: finderPath,
                pinyinIndex: pinyinIndex,
                pinyinFull: pinyinIndex.fullPinyin,
                pinyinInitials: pinyinIndex.initials,
                acronym: "f"
            ))
        }

        return results.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }
}
