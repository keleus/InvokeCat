import Foundation

/// Pure rules for hiding macOS 27.3+ Protection Override Live Activities and their fallback menu bar icon,
/// modelled after Disbar (https://github.com/stuible/disbar).
public enum ProtectionIndicatorRules {
    public struct ClientInfo: Equatable, Sendable {
        public let id: String
        public let displayName: String
        public let bundlePath: String?
        public let lastUsedUptime: TimeInterval?
        public let isActive: Bool

        public init(id: String, displayName: String, bundlePath: String?, lastUsedUptime: TimeInterval?, isActive: Bool) {
            self.id = id
            self.displayName = displayName
            self.bundlePath = bundlePath
            self.lastUsedUptime = lastUsedUptime
            self.isActive = isActive
        }
    }

    /// macOS keys `DisplayInUseState` clients as `bundle:<id>` or `path:<executable>`, whereas
    /// `APIUsageLiveActivityHiddenClients` and `_AXAPIUsageSetLiveActivityHiddenForClient` use the bare value.
    public static func normalizeIdentityKey(_ key: String) -> String {
        if key.hasPrefix("bundle:") { return String(key.dropFirst("bundle:".count)) }
        if key.hasPrefix("path:") { return String(key.dropFirst("path:".count)) }
        return key
    }

    public static func updatedHiddenClients(_ current: [String], ids: [String], hidden: Bool) -> [String] {
        var seen = Set<String>()
        let deduped = current.filter { seen.insert($0).inserted }
        if hidden {
            return deduped + ids.filter { seen.insert($0).inserted }
        }
        let removing = Set(ids)
        return deduped.filter { !removing.contains($0) }
    }

    /// Parses `com.apple.universalaccess`'s `DisplayInUseState` binary/data plist.
    public static func parseDisplayInUseClients(_ stateData: Data?) -> [ClientInfo] {
        guard let stateData,
              let plist = try? PropertyListSerialization.propertyList(from: stateData, options: [], format: nil) as? [String: Any],
              let entries = plist["clients"] as? [[String: Any]] else {
            return []
        }
        var result: [String: ClientInfo] = [:]
        var order: [String] = []
        for entry in entries {
            guard let client = entry["client"] as? [String: Any],
                  let identityKey = client["identityKey"] as? String else { continue }
            let id = normalizeIdentityKey(identityKey)
            let name = (client["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            var times: [Double] = []
            for key in ["addedTime", "lastTimedActivityTime"] {
                if let t = entry[key] as? Double { times.append(t) }
            }
            for tap in entry["taps"] as? [[String: Any]] ?? [] {
                if let t = tap["lastAssertedTime"] as? Double { times.append(t) }
            }
            let latest = times.max()
            let info = ClientInfo(id: id, displayName: name, bundlePath: client["bundlePath"] as? String, lastUsedUptime: latest, isActive: true)
            if result[id] == nil { order.append(id) }
            if let existing = result[id], (existing.lastUsedUptime ?? 0) > (latest ?? 0) {
                continue
            }
            result[id] = info
        }
        return order.compactMap { result[$0] }
    }

    /// Bundle IDs of third-party apps owning an enabled modifying (`defaultTap`) event tap.
    public static func filterTapOwners(
        _ taps: [(enabled: Bool, isDefault: Bool, pid: pid_t)],
        excludingBundleID: String? = nil,
        resolveBundleID: (pid_t) -> String?
    ) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tap in taps {
            guard tap.enabled, tap.isDefault, tap.pid > 0 else { continue }
            guard let bid = resolveBundleID(tap.pid),
                  !bid.isEmpty,
                  !bid.hasPrefix("com.apple."),
                  bid != excludingBundleID else { continue }
            if seen.insert(bid).inserted {
                result.append(bid)
            }
        }
        return result
    }

    // MARK: - Control Center `trackedApplications` (alternating [key, value, ...] array)

    public static func trackedPermission(in entries: [Any], target: String) -> Bool? {
        let matches = trackedIndices(in: entries, target: target)
        guard let first = matches.first,
              let allowed = (entries[first + 1] as? [String: Any])?["isAllowed"] as? Bool,
              matches.dropFirst().allSatisfy({ (entries[$0 + 1] as? [String: Any])?["isAllowed"] as? Bool == allowed })
        else { return nil }
        return allowed
    }

    public static func trackedEntriesSettingAllowed(_ entries: [Any], target: String, allowed: Bool) -> [Any]? {
        guard entries.count.isMultiple(of: 2) else { return nil }
        var updated = entries
        let matches = trackedIndices(in: entries, target: target)
        for index in matches {
            guard var value = entries[index + 1] as? [String: Any] else { return nil }
            value["isAllowed"] = allowed
            updated[index + 1] = value
        }
        if matches.isEmpty {
            let key = ["bundle": ["_0": target]]
            let value: [String: Any] = ["isAllowed": allowed, "location": key, "menuItemLocations": [key]]
            updated.insert(contentsOf: [key, value], at: 0)
        }
        return updated
    }

    public static func trackedEntriesRemovingTarget(_ entries: [Any], target: String) -> [Any] {
        let indices = Set(trackedIndices(in: entries, target: target).flatMap { [$0, $0 + 1] })
        return entries.enumerated().compactMap { indices.contains($0.offset) ? nil : $0.element }
    }

    private static func trackedIndices(in entries: [Any], target: String) -> [Int] {
        guard entries.count.isMultiple(of: 2) else { return [] }
        return stride(from: 0, to: entries.count, by: 2).filter { entry in
            guard let dict = entries[entry] as? [String: Any],
                  let bundle = dict["bundle"] as? [String: Any] else { return false }
            return bundle["_0"] as? String == target
        }
    }
}
