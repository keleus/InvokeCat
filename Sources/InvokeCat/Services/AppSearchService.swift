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
    private let iconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()
    private let queue = DispatchQueue(label: "com.invokecat.appsearch", qos: .userInitiated)
    private var lastScanDate: Date?
    private var needsRefresh = true
    private var isScanning = false
    private var directoryWatchers: [DispatchSourceFileSystemObject] = []

    private init() {
        setupDirectoryWatchers()
        refresh()
    }

    func refresh() {
        queue.async { [weak self] in
            self?.performScanLocked(force: true, maxAge: 0)
        }
    }

    /// Scans installed applications only if an application directory changed, no apps are loaded yet,
    /// or the previous scan is older than `maxAge` seconds.
    func refreshIfNeeded(maxAge: TimeInterval = 300) {
        queue.async { [weak self] in
            self?.performScanLocked(force: false, maxAge: maxAge)
        }
    }

    private func performScanLocked(force: Bool, maxAge: TimeInterval) {
        guard !isScanning else { return }
        if !force && !needsRefresh, let last = lastScanDate, Date().timeIntervalSince(last) < maxAge {
            return
        }
        isScanning = true
        needsRefresh = false
        let discovered = scanApplications()
        lastScanDate = Date()
        isScanning = false
        DispatchQueue.main.async { [weak self] in
            self?.apps = discovered
        }
    }

    private func setupDirectoryWatchers() {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        let watchedRoots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            homeApps
        ]

        for path in watchedRoots {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete],
                queue: queue
            )
            source.setEventHandler { [weak self] in
                self?.needsRefresh = true
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            directoryWatchers.append(source)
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
        fileIcon(forPath: app.path, pointSize: 32)
    }

    /// Returns a compact, downsampled RGBA bitmap icon (e.g. 64×64px = 16 KB) so AppKit / IconServices
    /// never retains full 1024×1024 multi-representation icon buffers in memory.
    func fileIcon(forPath path: String, pointSize: CGFloat = 32) -> NSImage {
        let cacheKey = "\(path)#\(Int(pointSize))" as NSString
        if let cached = iconCache.object(forKey: cacheKey) {
            return cached
        }

        let source = NSWorkspace.shared.icon(forFile: path)
        let pixelSize = max(16, Int((pointSize * 2).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        if let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .high
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            source.draw(
                in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
            NSGraphicsContext.restoreGraphicsState()

            if let cgImg = ctx.makeImage() {
                let compact = NSImage(cgImage: cgImg, size: NSSize(width: pointSize, height: pointSize))
                let byteCost = pixelSize * pixelSize * 4
                iconCache.setObject(compact, forKey: cacheKey, cost: byteCost)
                return compact
            }
        }

        source.size = NSSize(width: pointSize, height: pointSize)
        return source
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
