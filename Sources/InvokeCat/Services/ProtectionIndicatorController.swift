import AppKit
import Combine
import CoreGraphics
import Darwin
import Foundation
import InvokeCatCore
import notify
import os.log

struct ProtectionClientRow: Identifiable {
    let id: String
    let name: String
    let detail: String
    let isHidden: Bool
    let isActive: Bool
    let icon: NSImage?
}

private struct ClientSnapshot {
    let id: String
    let name: String
    let detail: String
    let isHidden: Bool
    let isActive: Bool
    let iconPath: String?
}

private enum ProtectionConstants {
    static let uaDomain = "com.apple.universalaccess"
    static let hiddenClientsKey = "APIUsageLiveActivityHiddenClients"
    static let hiddenChangedNotification = "com.apple.accessibility.api-usage.live-activity-hidden-clients.changed"

    static let agentBundleID = "com.apple.accessibility.AXVisualSupportAgent"
    static let statusItemKey = "NSStatusItem VisibleCC Item-0"
    static let ccPrefsFolder = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences"
    static let ccDomainPath = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter"
    static let ccTrackedKey = "trackedApplications"

    static let autoHiddenIDsKey = "protectionAutoHiddenClientIDs"
    static let uaBookmarkKey = "protectionBookmark.universalAccess"
    static let ccBookmarkKey = "protectionBookmark.controlCenter"
}

/// Background worker for Protection Indicator logic. Live Activity work runs on `workQueue` and all
/// menu-bar interceptor state runs serially on `iconQueue`; callbacks are delivered via main queue closures.
private final class ProtectionWorker: @unchecked Sendable {
    var onUAGrantNeeded: ((Bool, String) -> Void)?
    var onCCGrantNeeded: ((Bool, String) -> Void)?
    var onClientsSnapshot: (([ClientSnapshot]) -> Void)?

    private let workQueue = DispatchQueue(label: "com.invokecat.protection.work", qos: .utility)
    private let iconQueue = DispatchQueue(label: "com.invokecat.protection.icon", qos: .userInteractive)
    private let logReaderQueue = DispatchQueue(label: "com.invokecat.protection.log-reader", qos: .userInteractive)
    private static let logger = Logger(subsystem: "com.invokecat.app", category: "ProtectionIndicator")

    // Icon interceptor state — touched ONLY on `iconQueue`.
    private var iconActive = false
    private var iconArmed = false
    private var iconGen = 0
    private var iconSceneKey: String?
    private var iconExpectedItem = false
    private var lastRegisterAt = Date.distantPast
    private var lastUnregisterAt = Date.distantPast
    private var lastSnapshotAt = Date.distantPast
    private var quickDisallow: (() -> Bool)?
    private var logProcess: Process?
    private var logReader: DispatchSourceRead?

    private final class MenuIconPrefsBackup {
        static let savedKey = "protectionMenuBackup.saved"
        static let currentKey = "protectionMenuBackup.visibleCurrent"
        static let anyHostKey = "protectionMenuBackup.visibleAny"
        static let trackedAllowedKey = "protectionMenuBackup.trackedAllowed" // "absent" / "true" / "false"
    }

    // MARK: Public worker entry points

    func apply(autoHide: Bool, keepShown: [String], hideMenuIcon: Bool, forceMenuKick: Bool) {
        let keep = Set(keepShown)
        workQueue.async { [weak self] in
            guard let self, autoHide else { return }
            let domain = Self.persistedDomainOnQueue()
            let stateClients = ProtectionIndicatorRules.parseDisplayInUseClients(domain?["DisplayInUseState"] as? Data)
            let tapOwners = Self.activeModifyingTapBundleIDsOnQueue()
            let activeIDs = Set(stateClients.map(\.id) + tapOwners).subtracting(keep)
            guard let before = Self.persistedHiddenClients(in: domain) else { return }
            let missing = activeIDs.filter { !before.contains($0) }.sorted()
            guard !missing.isEmpty else { return }
            let after = self.setHiddenOnWorkQueue(missing, hidden: true)
            let savedAll = missing.allSatisfy { after?.contains($0) == true }
            if let after {
                var autoIDs = UserDefaults.standard.stringArray(forKey: ProtectionConstants.autoHiddenIDsKey) ?? []
                for id in missing where after.contains(id) && !autoIDs.contains(id) { autoIDs.append(id) }
                UserDefaults.standard.set(autoIDs, forKey: ProtectionConstants.autoHiddenIDsKey)
            }
            if !savedAll {
                self.reportUAFailure("自动隐藏灵动岛写入未保存：请点击「授权灵动岛设置」或授予完全磁盘访问。")
            } else {
                DispatchQueue.main.async { self.onUAGrantNeeded?(false, "") }
            }
        }

        iconQueue.async { [weak self] in
            guard let self else { return }
            if hideMenuIcon {
                self.startIconHidingOnQueue(forceKick: forceMenuKick)
            } else {
                self.stopIconHidingAndRestoreOnQueue()
            }
        }
    }

    func removeAutoHiddenClients() {
        workQueue.async { [weak self] in
            guard let self else { return }
            let added = UserDefaults.standard.stringArray(forKey: ProtectionConstants.autoHiddenIDsKey) ?? []
            UserDefaults.standard.removeObject(forKey: ProtectionConstants.autoHiddenIDsKey)
            if !added.isEmpty { _ = self.setHiddenOnWorkQueue(added, hidden: false) }
            self.refreshClients()
        }
    }

    func setClientHidden(_ id: String, hidden: Bool) {
        workQueue.async { [weak self] in
            guard let self else { return }
            var autoIDs = UserDefaults.standard.stringArray(forKey: ProtectionConstants.autoHiddenIDsKey) ?? []
            autoIDs.removeAll { $0 == id }
            UserDefaults.standard.set(autoIDs, forKey: ProtectionConstants.autoHiddenIDsKey)
            let after = self.setHiddenOnWorkQueue([id], hidden: hidden)
            if let after, after.contains(id) == hidden {
                DispatchQueue.main.async { self.onUAGrantNeeded?(false, "") }
            } else {
                self.reportUAFailure("写入未保存：需要授权访问 com.apple.universalaccess.plist（或完全磁盘访问权限）。")
            }
            self.refreshClients()
        }
    }

    func refreshClients() {
        workQueue.async { [weak self] in
            guard let self else { return }
            let domain = Self.persistedDomainOnQueue()
            let stateClients = ProtectionIndicatorRules.parseDisplayInUseClients(domain?["DisplayInUseState"] as? Data)
            let hiddenIDs = Self.persistedHiddenClients(in: domain)
                ?? (CFPreferencesCopyValue(ProtectionConstants.hiddenClientsKey as CFString, ProtectionConstants.uaDomain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? [])
            let hiddenSet = Set(hiddenIDs)
            let nowUptime = ProcessInfo.processInfo.systemUptime

            var byID: [String: ProtectionIndicatorRules.ClientInfo] = [:]
            var order: [String] = []
            for client in stateClients {
                byID[client.id] = client
                order.append(client.id)
            }
            for id in hiddenIDs where byID[id] == nil {
                byID[id] = ProtectionIndicatorRules.ClientInfo(id: id, displayName: id, bundlePath: nil, lastUsedUptime: nil, isActive: false)
                order.append(id)
            }
            let sorted = order.compactMap { byID[$0] }.sorted { lhs, rhs in
                let lActive = lhs.lastUsedUptime.map { nowUptime - $0 < 90 } ?? false
                let rActive = rhs.lastUsedUptime.map { nowUptime - $0 < 90 } ?? false
                if lActive != rActive { return lActive }
                return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
            }

            let snapshots: [ClientSnapshot] = sorted.map { info in
                let iconPath: String? = {
                    if let bp = info.bundlePath, bp.hasSuffix(".app") { return bp }
                    if info.id.hasPrefix("/"), let appRange = info.id.range(of: ".app") {
                        return String(info.id[..<appRange.upperBound])
                    }
                    if info.id.hasPrefix("/") { return info.bundlePath }
                    return nil // bundle id resolved on main via NSWorkspace
                }()
                let name = info.displayName == info.id ? Self.friendlyName(for: info.id) : info.displayName
                let detail = info.id.hasPrefix("/") ? URL(fileURLWithPath: info.id).lastPathComponent : info.id
                let hidden = hiddenSet.contains(info.id) || Self.privateIsHidden(info.id)
                let active = info.lastUsedUptime.map { nowUptime - $0 < 90 } ?? false
                return ClientSnapshot(id: info.id, name: name, detail: detail, isHidden: hidden, isActive: active, iconPath: iconPath)
            }

            DispatchQueue.main.async {
                self.onClientsSnapshot?(snapshots)
            }
        }
    }

    func shutdown() {
        iconQueue.async { [weak self] in
            guard let self else { return }
            self.iconActive = false
            self.stopLogStreamOnQueue()
        }
    }

    private func reportUAFailure(_ message: String) {
        DispatchQueue.main.async {
            self.onUAGrantNeeded?(true, message)
        }
    }

    private static func friendlyName(for clientID: String) -> String {
        if clientID.hasPrefix("/") { return URL(fileURLWithPath: clientID).deletingPathExtension().lastPathComponent }
        return clientID
    }

    // MARK: Universal Access hidden list (workQueue)

    private typealias SetHiddenFn = @convention(c) (CFString, Bool) -> Bool
    private typealias GetHiddenFn = @convention(c) (CFString) -> Bool

    private static let setHiddenFn: SetHiddenFn? = {
        guard let h = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY), let s = dlsym(h, "_AXAPIUsageSetLiveActivityHiddenForClient") else { return nil }
        return unsafeBitCast(s, to: SetHiddenFn.self)
    }()

    private static let getHiddenFn: GetHiddenFn? = {
        guard let h = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY), let s = dlsym(h, "_AXAPIUsageLiveActivityHiddenForClient") else { return nil }
        return unsafeBitCast(s, to: GetHiddenFn.self)
    }()

    private static func privateIsHidden(_ id: String) -> Bool {
        getHiddenFn?(id as CFString) ?? false
    }

    private static func runDefaults(_ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    private static func persistedDomainOnQueue() -> [String: Any]? {
        guard let data = runDefaults(["export", ProtectionConstants.uaDomain, "-"]) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func persistedHiddenClients(in domain: [String: Any]?) -> [String]? {
        guard let domain else { return nil }
        if domain[ProtectionConstants.hiddenClientsKey] == nil { return [] }
        return domain[ProtectionConstants.hiddenClientsKey] as? [String]
    }

    private func setHiddenOnWorkQueue(_ ids: [String], hidden: Bool) -> [String]? {
        guard !ids.isEmpty else { return Self.persistedHiddenClients(in: Self.persistedDomainOnQueue()) }
        guard let before = Self.persistedHiddenClients(in: Self.persistedDomainOnQueue()) else { return nil }
        let pending = ids.filter { before.contains($0) != hidden }
        if pending.isEmpty { return before }

        if let setter = Self.setHiddenFn {
            for id in pending { _ = setter(id as CFString, hidden) }
        }

        guard var current = Self.persistedHiddenClients(in: Self.persistedDomainOnQueue()) else { return nil }
        let unsaved = pending.filter { current.contains($0) != hidden }
        if !unsaved.isEmpty {
            // Private setter writes via CFPreferences which cfprefsd can refuse silently; fall back to defaults + Darwin notify.
            let updated = ProtectionIndicatorRules.updatedHiddenClients(current, ids: unsaved, hidden: hidden)
            if Self.runDefaults(["write", ProtectionConstants.uaDomain, ProtectionConstants.hiddenClientsKey, "-array"] + updated) != nil {
                notify_post(ProtectionConstants.hiddenChangedNotification)
            }
            current = Self.persistedHiddenClients(in: Self.persistedDomainOnQueue()) ?? current
        }
        return current
    }

    private static func activeModifyingTapBundleIDsOnQueue() -> [String] {
        var taps = Array(repeating: CGEventTapInformation(), count: 128)
        var count: UInt32 = 0
        guard CGGetEventTapList(UInt32(taps.count), &taps, &count) == .success else { return [] }
        let entries = taps.prefix(Int(min(count, UInt32(taps.count)))).map {
            (enabled: $0.enabled, isDefault: $0.options == .defaultTap, pid: $0.tappingProcess)
        }
        return ProtectionIndicatorRules.filterTapOwners(entries, excludingBundleID: nil) { pid in
            NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        }
    }

    // MARK: Menu bar fallback icon hiding (iconQueue)

    private func startIconHidingOnQueue(forceKick: Bool) {
        if !iconActive {
            iconActive = true
            backupMenuPrefsOnQueueIfNeeded()
            writeStatusItemVisibleOnQueue(false)
        }
        startLogStreamOnQueue()
        if forceKick || !iconArmed {
            kickMenuIconDisallowOnQueue()
        }
        writeStatusItemVisibleOnQueue(false)
    }

    private func stopIconHidingAndRestoreOnQueue() {
        guard iconActive || UserDefaults.standard.bool(forKey: MenuIconPrefsBackup.savedKey) else { return }
        iconActive = false
        iconGen += 1
        iconArmed = false
        quickDisallow = nil
        stopLogStreamOnQueue()
        restoreMenuPrefsOnQueue()
        DispatchQueue.main.async { self.onCCGrantNeeded?(false, "") }
    }

    private func writeStatusItemVisibleOnQueue(_ value: Bool) {
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            CFPreferencesSetValue(ProtectionConstants.statusItemKey as CFString, value as CFBoolean, ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
            CFPreferencesSynchronize(ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
        }
    }

    private func backupMenuPrefsOnQueueIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: MenuIconPrefsBackup.savedKey) else { return }
        for (key, host) in [(MenuIconPrefsBackup.currentKey, kCFPreferencesCurrentHost), (MenuIconPrefsBackup.anyHostKey, kCFPreferencesAnyHost)] {
            CFPreferencesSynchronize(ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
            let raw = CFPreferencesCopyValue(ProtectionConstants.statusItemKey as CFString, ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
            d.set(raw == nil ? "missing" : (raw as? Bool == true ? "true" : "false"), forKey: key)
        }
        d.set(permissionStringOnQueue(), forKey: MenuIconPrefsBackup.trackedAllowedKey)
        d.set(true, forKey: MenuIconPrefsBackup.savedKey)
    }

    private func permissionStringOnQueue() -> String {
        guard let entries = readTrackedEntriesOnQueue() else { return "absent" }
        guard let allowed = ProtectionIndicatorRules.trackedPermission(in: entries, target: ProtectionConstants.agentBundleID) else { return "absent" }
        return allowed ? "true" : "false"
    }

    private func restoreMenuPrefsOnQueue() {
        let d = UserDefaults.standard
        guard d.bool(forKey: MenuIconPrefsBackup.savedKey) else { return }
        for (key, host) in [(MenuIconPrefsBackup.currentKey, kCFPreferencesCurrentHost), (MenuIconPrefsBackup.anyHostKey, kCFPreferencesAnyHost)] {
            let val = d.string(forKey: key) ?? "missing"
            let raw: CFPropertyList? = val == "missing" ? nil : ((val == "true") as CFBoolean)
            CFPreferencesSetValue(ProtectionConstants.statusItemKey as CFString, raw, ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
            CFPreferencesSynchronize(ProtectionConstants.agentBundleID as CFString, kCFPreferencesCurrentUser, host)
        }
        switch d.string(forKey: MenuIconPrefsBackup.trackedAllowedKey) ?? "absent" {
        case "true": writeTrackedAllowedOnQueue(true)
        case "false": writeTrackedAllowedOnQueue(false)
        default: removeTrackedEntryOnQueue()
        }
        d.removeObject(forKey: MenuIconPrefsBackup.savedKey)
    }

    // MARK: Icon interceptor state machine (iconQueue)

    private func kickMenuIconDisallowOnQueue() {
        writeStatusItemVisibleOnQueue(false)
        let current = permissionStringOnQueue()
        if current == "false" {
            // MenuBarAgent only obeys an allowed -> disallowed transition made after it creates the item.
            writeTrackedAllowedOnQueue(true)
            let gen = bumpIconGen()
            iconQueue.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, self.iconActive, self.iconGen == gen else { return }
                self.disarmIconOnQueue(caught: false)
            }
        } else {
            writeTrackedAllowedOnQueue(false)
            scheduleRearmCheckOnQueue(after: 1.5, attempts: 8)
        }
    }

    private func bumpIconGen() -> Int {
        iconGen += 1
        return iconGen
    }

    private func armIconOnQueue(after delay: TimeInterval) {
        guard iconActive, !iconArmed else { return }
        let gen = bumpIconGen()
        iconQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.iconActive, self.iconGen == gen, !self.iconArmed else { return }
            self.iconArmed = true
            if self.writeTrackedAllowedOnQueue(true) {
                self.prepareQuickDisallowOnQueue()
            } else {
                self.iconArmed = false
            }
        }
    }

    private func disarmIconOnQueue(caught: Bool) {
        guard iconActive else { return }
        _ = bumpIconGen()
        iconArmed = false
        let written = (caught && quickDisallow?() == true) || writeTrackedAllowedOnQueue(false)
        quickDisallow = nil
        writeStatusItemVisibleOnQueue(false)
        Self.logger.notice("Menu bar icon disallow applied (caught: \(caught, privacy: .public), written: \(written, privacy: .public))")
        if written {
            scheduleRearmCheckOnQueue(after: 1.5, attempts: 8)
        }
    }

    private func scheduleRearmCheckOnQueue(after delay: TimeInterval, attempts: Int) {
        iconQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.iconActive, !self.iconArmed else { return }
            let now = Date()
            let absent = self.lastUnregisterAt >= self.lastRegisterAt
                || (self.lastSnapshotAt <= self.lastUnregisterAt && now.timeIntervalSince(self.lastRegisterAt) > 1.2)
            if absent {
                self.armIconOnQueue(after: 0)
            } else if attempts > 1 {
                self.scheduleRearmCheckOnQueue(after: 1.5, attempts: attempts - 1)
            }
        }
    }

    private func prepareQuickDisallowOnQueue() {
        guard let raw = readTrackedDataOnQueue(),
              let entries = try? parseTrackedData(raw),
              let updated = ProtectionIndicatorRules.trackedEntriesSettingAllowed(entries, target: ProtectionConstants.agentBundleID, allowed: false),
              let list = try? PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0) else {
            quickDisallow = nil
            return
        }
        // Called from `disarmIconOnQueue` which already runs on `iconQueue`; never re-sync onto `iconQueue`.
        quickDisallow = { [weak self] in
            guard let self, self.iconActive, self.readTrackedDataOnQueue() == raw else { return false }
            return self.writeTrackedDataOnQueue(list)
        }
    }

    // MARK: Unified log stream for MenuBarAgent status-item events (iconQueue)

    private final class LogLineBox: @unchecked Sendable {
        var buffer = Data()
    }

    private func startLogStreamOnQueue() {
        guard logProcess == nil else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = [
            "stream", "--style", "compact", "--level", "default", "--predicate",
            #"(process == "MenuBarAgent" AND ((eventMessage CONTAINS "AXVisualSupportAgent" AND eventMessage CONTAINS "com.apple.appkit.status-items:") OR eventMessage CONTAINS "Creating status item" OR (eventMessage CONTAINS "trackedApplications"))) OR (process == "AXVisualSupportAgent" AND (eventMessage CONTAINS "Showing the menu extra" OR eventMessage CONTAINS "Removed the menu extra"))"#
        ]
        p.qualityOfService = .userInteractive
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        let box = LogLineBox()
        let output = pipe.fileHandleForReading
        let reader = DispatchSource.makeReadSource(fileDescriptor: output.fileDescriptor, queue: logReaderQueue)
        let iconQueue = self.iconQueue
        reader.setEventHandler { [weak reader, weak self] in
            let data = output.availableData
            guard !data.isEmpty else {
                reader?.cancel()
                return
            }
            box.buffer.append(data)
            var lines: [String] = []
            while let nl = box.buffer.firstIndex(of: 0x0A) {
                lines.append(String(decoding: box.buffer[..<nl], as: UTF8.self))
                box.buffer.removeSubrange(...nl)
            }
            guard !lines.isEmpty else { return }
            iconQueue.async { [weak self] in
                guard let self else { return }
                for line in lines { self.handleIconLogLineOnQueue(line) }
            }
        }
        reader.setCancelHandler {
            try? output.close()
        }
        p.terminationHandler = { [weak self] ended in
            iconQueue.async { [weak self] in
                guard let self, self.logProcess === ended else { return }
                self.logProcess = nil
                self.logReader?.cancel()
                self.logReader = nil
                if self.iconActive {
                    self.iconQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        guard let self, self.iconActive else { return }
                        self.startLogStreamOnQueue()
                    }
                }
            }
        }
        reader.activate()
        do {
            try p.run()
            logProcess = p
            logReader = reader
        } catch {
            reader.cancel()
            logProcess = nil
            logReader = nil
        }
    }

    private func stopLogStreamOnQueue() {
        logProcess?.terminationHandler = nil
        if let p = logProcess, p.isRunning { p.terminate() }
        logReader?.cancel()
        logReader = nil
        logProcess = nil
    }

    private func handleIconLogLineOnQueue(_ line: String) {
        guard iconActive, !line.hasPrefix("Filtering the log data") else { return }
        if line.contains(" MenuBarAgent[") {
            let agentScene = line.contains(ProtectionConstants.agentBundleID) && line.contains("com.apple.appkit.status-items:")
            if agentScene, line.contains("Registered new scene:") {
                let now = Date()
                lastRegisterAt = now
                if line.contains("Snapshot-") { lastSnapshotAt = now }
                if let range = line.range(of: "com.apple.appkit.status-items:") {
                    let key = String(line[range.upperBound...].prefix(36))
                    if key != iconSceneKey {
                        iconSceneKey = key
                        iconExpectedItem = true
                    }
                }
                if iconArmed {
                    // Catch on item creation immediately, or fall back after 0.5s.
                    let gen = iconGen
                    iconQueue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self, self.iconActive, self.iconGen == gen, self.iconArmed else { return }
                        self.disarmIconOnQueue(caught: true)
                    }
                }
            } else if agentScene, line.contains("Unregistering scene:") {
                lastUnregisterAt = Date()
                iconExpectedItem = false
                armIconOnQueue(after: 0.4)
            } else if line.contains("Creating status item ") {
                if iconExpectedItem {
                    iconExpectedItem = false
                    disarmIconOnQueue(caught: true)
                }
            } else if line.contains("Preferences: changed 'trackedApplications'") {
                if iconArmed { prepareQuickDisallowOnQueue() }
            }
        } else if line.contains(" AXVisualSupportAgent[") {
            if line.contains("Showing the menu extra") {
                let gen = bumpIconGen()
                iconQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    guard let self, self.iconActive, self.iconGen == gen, self.iconArmed else { return }
                    self.disarmIconOnQueue(caught: true)
                }
            } else if line.contains("Removed the menu extra") {
                armIconOnQueue(after: 0.4)
            }
        }
    }

    // MARK: trackedApplications plist I/O via CFPreferences (iconQueue)

    private func readTrackedDataOnQueue() -> Data? {
        let domain = ProtectionConstants.ccDomainPath as CFString
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(ProtectionConstants.ccTrackedKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data
    }

    private func parseTrackedData(_ data: Data) throws -> [Any] {
        guard let entries = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any], entries.count.isMultiple(of: 2) else {
            throw NSError(domain: "ProtectionIndicator", code: 1)
        }
        return entries
    }

    private func readTrackedEntriesOnQueue() -> [Any]? {
        guard let data = readTrackedDataOnQueue(), let entries = try? parseTrackedData(data) else { return nil }
        return entries
    }

    @discardableResult
    private func writeTrackedDataOnQueue(_ data: Data) -> Bool {
        let domain = ProtectionConstants.ccDomainPath as CFString
        CFPreferencesSetValue(ProtectionConstants.ccTrackedKey as CFString, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return false }
        return (CFPreferencesCopyValue(ProtectionConstants.ccTrackedKey as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data) == data
    }

    @discardableResult
    private func writeTrackedAllowedOnQueue(_ allowed: Bool) -> Bool {
        guard let entries = readTrackedEntriesOnQueue(),
              let updated = ProtectionIndicatorRules.trackedEntriesSettingAllowed(entries, target: ProtectionConstants.agentBundleID, allowed: allowed),
              let data = try? PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0) else {
            DispatchQueue.main.async {
                self.onCCGrantNeeded?(true, "无法读取/解析菜单栏设置（Control Center 容器），请点击「授权菜单栏文件夹」或授予完全磁盘访问。")
            }
            return false
        }
        let ok = writeTrackedDataOnQueue(data)
        if !ok {
            DispatchQueue.main.async {
                self.onCCGrantNeeded?(true, "菜单栏设置写入未保存，请点击「授权菜单栏文件夹」或授予完全磁盘访问。")
            }
        } else {
            DispatchQueue.main.async {
                self.onCCGrantNeeded?(false, "")
            }
        }
        return ok
    }

    @discardableResult
    private func removeTrackedEntryOnQueue() -> Bool {
        guard let entries = readTrackedEntriesOnQueue(),
              let data = try? PropertyListSerialization.data(fromPropertyList: ProtectionIndicatorRules.trackedEntriesRemovingTarget(entries, target: ProtectionConstants.agentBundleID), format: .binary, options: 0) else {
            return false
        }
        return writeTrackedDataOnQueue(data)
    }
}

/// Hides macOS 27.3+ "System & App Protection Override" Live Activities (the Dynamic Island pill) and,
/// optionally, the `AXVisualSupportAgent` fallback menu bar icon they leave behind.
/// Reference: Disbar (https://github.com/stuible/disbar).
/// All features default to off and never touch system settings or request file access until opted in.
@MainActor
final class ProtectionIndicatorController: NSObject, ObservableObject {
    static let shared = ProtectionIndicatorController()

    @Published private(set) var clients: [ProtectionClientRow] = []
    @Published private(set) var statusMessage: String = ""
    @Published private(set) var needsUniversalAccessGrant = false
    @Published private(set) var needsControlCenterGrant = false

    private let worker = ProtectionWorker()
    private var cancellables = Set<AnyCancellable>()
    private var pollTimer: Timer?
    private var stateKVO: DefaultsKeyObserver?
    private var tapNotifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var hiddenNotifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var unlockNotifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var wakeObserver: NSObjectProtocol?
    private var eventApplyWorkItem: DispatchWorkItem?
    private var started = false
    private var wasAutoHide = false
    private var accessedSecurityURLs: [URL] = []

    private override init() {
        super.init()
        worker.onUAGrantNeeded = { [weak self] needed, msg in
            Task { @MainActor [weak self] in
                self?.needsUniversalAccessGrant = needed
                if needed { self?.statusMessage = msg }
            }
        }
        worker.onCCGrantNeeded = { [weak self] needed, msg in
            Task { @MainActor [weak self] in
                self?.needsControlCenterGrant = needed
                if needed { self?.statusMessage = msg }
            }
        }
        worker.onClientsSnapshot = { [weak self] snapshots in
            Task { @MainActor [weak self] in
                self?.clients = snapshots.map { snap in
                    let iconPath = snap.iconPath ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: snap.id)?.path
                    return ProtectionClientRow(
                        id: snap.id, name: snap.name, detail: snap.detail,
                        isHidden: snap.isHidden, isActive: snap.isActive,
                        icon: iconPath.map { NSWorkspace.shared.icon(forFile: $0) }
                    )
                }
            }
        }
    }

    deinit {
        pollTimer?.invalidate()
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        restoreSecurityBookmarks()

        var token: Int32 = NOTIFY_TOKEN_INVALID
        if notify_register_dispatch(ProtectionConstants.hiddenChangedNotification, &token, .main, { [weak self] _ in
            Task { @MainActor in self?.refreshClients() }
        }) == NOTIFY_STATUS_OK {
            hiddenNotifyToken = token
        }

        AppSettingsStore.shared.$data
            .sink { [weak self] data in
                self?.configurationChanged(data)
            }
            .store(in: &cancellables)
        refreshClients()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        stateKVO?.invalidate()
        stateKVO = nil
        if tapNotifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(tapNotifyToken); tapNotifyToken = NOTIFY_TOKEN_INVALID }
        if hiddenNotifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(hiddenNotifyToken); hiddenNotifyToken = NOTIFY_TOKEN_INVALID }
        if unlockNotifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(unlockNotifyToken); unlockNotifyToken = NOTIFY_TOKEN_INVALID }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver); self.wakeObserver = nil }
        worker.shutdown()
        started = false
    }

    private func configurationChanged(_ data: AppSettingsData) {
        let autoHide = data.resolvedProtectionAutoHideLiveActivity
        let enabled = autoHide || data.resolvedProtectionHideMenuBarIcon

        if autoHide != wasAutoHide {
            wasAutoHide = autoHide
            if !autoHide { worker.removeAutoHiddenClients() }
        }

        if enabled && pollTimer == nil {
            installActiveWatchers()
        } else if !enabled && pollTimer != nil {
            removeActiveWatchers()
        }

        applyConfiguration(forceMenuKick: false)
    }

    private func installActiveWatchers() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.applyConfiguration(forceMenuKick: false)
                self?.refreshClients()
            }
        }
        if let defaults = UserDefaults(suiteName: ProtectionConstants.uaDomain) {
            stateKVO = DefaultsKeyObserver(defaults: defaults, keyPath: "DisplayInUseState") { [weak self] _ in
                Task { @MainActor in self?.scheduleEventApply() }
            }
        }
        if tapNotifyToken == NOTIFY_TOKEN_INVALID {
            var token: Int32 = NOTIFY_TOKEN_INVALID
            if notify_register_dispatch("com.apple.coregraphics.eventTapAdded", &token, .main, { [weak self] _ in
                Task { @MainActor in self?.scheduleEventApply() }
            }) == NOTIFY_STATUS_OK {
                tapNotifyToken = token
            }
        }
        if unlockNotifyToken == NOTIFY_TOKEN_INVALID {
            var token: Int32 = NOTIFY_TOKEN_INVALID
            if notify_register_dispatch("com.apple.screenIsUnlocked", &token, .main, { [weak self] _ in
                Task { @MainActor in self?.handleWakeOrUnlock() }
            }) == NOTIFY_STATUS_OK {
                unlockNotifyToken = token
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handleWakeOrUnlock() }
        }
    }

    private func removeActiveWatchers() {
        pollTimer?.invalidate()
        pollTimer = nil
        stateKVO?.invalidate()
        stateKVO = nil
        if tapNotifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(tapNotifyToken); tapNotifyToken = NOTIFY_TOKEN_INVALID }
        if unlockNotifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(unlockNotifyToken); unlockNotifyToken = NOTIFY_TOKEN_INVALID }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver); self.wakeObserver = nil }
    }

    private func handleWakeOrUnlock() {
        applyConfiguration(forceMenuKick: true)
        refreshClients()
    }

    private func scheduleEventApply() {
        eventApplyWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.applyConfiguration(forceMenuKick: false) }
        }
        eventApplyWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    private func applyConfiguration(forceMenuKick: Bool) {
        let data = AppSettingsStore.shared.data
        worker.apply(
            autoHide: data.resolvedProtectionAutoHideLiveActivity,
            keepShown: data.resolvedProtectionKeepShownClientIDs,
            hideMenuIcon: data.resolvedProtectionHideMenuBarIcon,
            forceMenuKick: forceMenuKick
        )
    }

    // MARK: - Public actions from Settings UI

    func applyFromUser() {
        applyConfiguration(forceMenuKick: true)
        refreshClients()
        if needsUniversalAccessGrant || needsControlCenterGrant {
            statusMessage = "部分写入被 macOS 权限拦截，请点击下方按钮授权对应设置文件（或授予完全磁盘访问）。"
        } else {
            statusMessage = "已应用当前配置。"
        }
    }

    func setClientHidden(_ id: String, hidden: Bool) {
        let store = AppSettingsStore.shared
        var keep = store.data.resolvedProtectionKeepShownClientIDs
        if hidden {
            keep.removeAll { $0 == id }
        } else if !keep.contains(id) {
            keep.append(id)
        }
        store.data.protectionKeepShownClientIDs = keep
        worker.setClientHidden(id, hidden: hidden)
    }

    func refreshClients() {
        worker.refreshClients()
    }

    // MARK: - File access grants (NSOpenPanel per-file/folder intent + security-scoped bookmarks)

    func grantUniversalAccessFileAccess() {
        requestFolderOrFileGrant(
            targetPath: NSHomeDirectory() + "/Library/Preferences/com.apple.universalaccess.plist",
            isFolder: false,
            bookmarkKey: ProtectionConstants.uaBookmarkKey,
            title: "授权灵动岛设置文件",
            message: "已选中 com.apple.universalaccess.plist，点击「允许访问」授权 InvokeCat 修改灵动岛隐藏列表。"
        )
    }

    func grantControlCenterAccess() {
        requestFolderOrFileGrant(
            targetPath: ProtectionConstants.ccPrefsFolder,
            isFolder: true,
            bookmarkKey: ProtectionConstants.ccBookmarkKey,
            title: "授权菜单栏设置文件夹",
            message: "请选择该 Preferences 文件夹并点击「允许访问」，授权修改菜单栏图标显示列表。"
        )
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func requestFolderOrFileGrant(targetPath: String, isFolder: Bool, bookmarkKey: String, title: String, message: String) {
        let target = URL(fileURLWithPath: targetPath).standardizedFileURL
        if isFolder {
            let fd = open(target.path, O_RDONLY)
            if fd >= 0 { close(fd) }
        }
        NSApp.activate(ignoringOtherApps: true)
        let delegate = OnlyTargetPanelDelegate(path: target.path)
        let panel = NSOpenPanel()
        panel.delegate = delegate
        panel.canChooseFiles = !isFolder
        panel.canChooseDirectories = isFolder
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = target
        panel.title = title
        panel.message = message
        panel.prompt = "允许访问"

        guard panel.runModal() == .OK, let picked = panel.url?.standardizedFileURL, picked.path == target.path else { return }
        if let bookmark = try? picked.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        }
        if picked.startAccessingSecurityScopedResource() {
            accessedSecurityURLs.append(picked)
        }
        needsUniversalAccessGrant = false
        needsControlCenterGrant = false
        statusMessage = "已授权，正在重新应用…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.applyConfiguration(forceMenuKick: true)
        }
    }

    private func restoreSecurityBookmarks() {
        for key in [ProtectionConstants.uaBookmarkKey, ProtectionConstants.ccBookmarkKey] {
            guard let data = UserDefaults.standard.data(forKey: key) else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale) else { continue }
            _ = url.startAccessingSecurityScopedResource()
            accessedSecurityURLs.append(url)
            if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: key)
            }
        }
    }
}

// MARK: - Helpers

private final class OnlyTargetPanelDelegate: NSObject, NSOpenSavePanelDelegate {
    let path: String
    init(path: String) { self.path = path }
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        url.standardizedFileURL.path == path
    }
}

private final class DefaultsKeyObserver: NSObject {
    private let defaults: UserDefaults
    private let keyPath: String
    private let onChange: @Sendable (Any?) -> Void
    private var invalidated = false

    init(defaults: UserDefaults, keyPath: String, onChange: @escaping @Sendable (Any?) -> Void) {
        self.defaults = defaults
        self.keyPath = keyPath
        self.onChange = onChange
        super.init()
        defaults.addObserver(self, forKeyPath: keyPath, options: [.new], context: nil)
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == self.keyPath else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }
        onChange(change?[.newKey])
    }

    func invalidate() {
        guard !invalidated else { return }
        invalidated = true
        defaults.removeObserver(self, forKeyPath: keyPath)
    }

    deinit { invalidate() }
}
