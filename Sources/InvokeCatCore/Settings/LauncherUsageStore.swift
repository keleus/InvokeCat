import Combine
import Foundation

public struct LauncherUsageRecord: Codable, Equatable, Sendable {
    public var count: Int
    public var lastUsedAt: Date

    public init(count: Int, lastUsedAt: Date = Date()) {
        self.count = count
        self.lastUsedAt = lastUsedAt
    }
}

/// Unified frequency & recency (frecency) store shared by all Launcher items (Apps & built-in features).
public final class LauncherUsageStore: ObservableObject {
    public static let shared = LauncherUsageStore()

    @Published public private(set) var records: [String: LauncherUsageRecord] = [:]

    private let fileURL: URL
    private let legacyAppUsageURL: URL?

    public init(fileURL: URL? = nil, legacyAppUsageURL: URL? = nil) {
        let base = AppSettingsStore.appSupportDirectory
        self.fileURL = fileURL ?? base.appendingPathComponent("launcher_usage.json")
        self.legacyAppUsageURL = legacyAppUsageURL ?? (fileURL == nil ? base.appendingPathComponent("app_usage.json") : nil)
        load()
    }

    public func recordUsage(for id: String, at date: Date = Date()) {
        guard !id.isEmpty else { return }
        var record = records[id] ?? LauncherUsageRecord(count: 0, lastUsedAt: date)
        record.count += 1
        record.lastUsedAt = date
        records[id] = record
        save()
    }

    public func count(for id: String) -> Int {
        records[id]?.count ?? 0
    }

    public func lastUsedAt(for id: String) -> Date? {
        records[id]?.lastUsedAt
    }

    /// Combined frequency + recency score used to rank apps and built-in features uniformly.
    /// Higher usage count dominates; recency breaks ties and gives a gentle boost to recently used items.
    public func frecencyScore(for id: String, now: Date = Date()) -> Double {
        guard let record = records[id], record.count > 0 else { return 0 }
        let ageHours = max(0, now.timeIntervalSince(record.lastUsedAt) / 3600.0)
        // Decays smoothly from 35 pts (just used) to ~0 pts over ~2 weeks
        let recencyBonus = 35.0 / (1.0 + ageHours / 24.0)
        return Double(record.count) * 100.0 + recencyBonus
    }

    /// Frequency boost added onto FuzzyMatcher scores during non-empty search queries.
    public func searchBoost(for id: String, now: Date = Date()) -> Int {
        guard let record = records[id], record.count > 0 else { return 0 }
        let ageHours = max(0, now.timeIntervalSince(record.lastUsedAt) / 3600.0)
        let recency = Int((25.0 / (1.0 + ageHours / 24.0)).rounded())
        return min(260, record.count * 22 + recency)
    }

    private func load() {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path),
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: LauncherUsageRecord].self, from: data) {
            records = decoded
            return
        }

        // One-time seamless migration from legacy app_usage.json ([path: Int])
        if let legacyURL = legacyAppUsageURL,
           fm.fileExists(atPath: legacyURL.path),
           let data = try? Data(contentsOf: legacyURL),
           let legacyCounts = try? JSONDecoder().decode([String: Int].self, from: data),
           !legacyCounts.isEmpty {
            let migratedDate = Date().addingTimeInterval(-3600)
            var migrated: [String: LauncherUsageRecord] = [:]
            for (path, count) in legacyCounts where count > 0 {
                migrated["app:\(path)"] = LauncherUsageRecord(count: count, lastUsedAt: migratedDate)
            }
            records = migrated
            save()
        }
    }

    private func save() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(records)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("[InvokeCat] Failed to save launcher usage: \(error)")
        }
    }
}
