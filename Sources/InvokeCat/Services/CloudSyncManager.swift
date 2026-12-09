import AppKit
import Foundation
import InvokeCatCore
import Security

enum CloudSyncState: Equatable {
    case disabled
    case needsConfiguration(String)
    case syncing
    case synced(Date)
    case error(String)

    var badgeText: String {
        switch self {
        case .disabled:
            return "未启用"
        case .needsConfiguration(let hint):
            return hint
        case .syncing:
            return "正在同步…"
        case .synced:
            return "已同步"
        case .error:
            return "同步异常"
        }
    }
}

private enum SyncPassphraseKeychain {
    private static let service = "com.invokecat.cloudsync"
    private static let account = "sync-passphrase"

    static func load() -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    @discardableResult
    static func save(_ passphrase: String) -> OSStatus {
        let data = Data(passphrase.utf8)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData] = data
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil)
        }

        // Fallback: delete stale ACL item and re-add cleanly
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func delete() {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class CloudSyncManager: ObservableObject {
    static let shared = CloudSyncManager()

    @Published private(set) var state: CloudSyncState = .disabled
    @Published private(set) var hasSavedPassphrase: Bool = false
    @Published private(set) var hasExistingRemoteVault: Bool = false
    @Published private(set) var isICloudDriveAvailable: Bool = false
    @Published private(set) var lastSyncedAt: Date? = nil
    @Published private(set) var lastSummary: String = ""

    /// Called on MainActor whenever remote sync updates local syncable settings (e.g., to refresh global hotkeys).
    var onRemoteSettingsApplied: (() -> Void)?

    private let syncQueue = DispatchQueue(label: "com.invokecat.cloudsync.worker", qos: .utility)
    private var cachedPassphrase: String?
    private var lastKnownVaultDigest: String?
    private var isSyncInFlight = false
    private var pendingFollowUpSync = false

    private var localDebounceWorkItem: DispatchWorkItem?
    private var remoteDebounceWorkItem: DispatchWorkItem?
    private var pollTimer: Timer?
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var watchedDirectoryFD: Int32 = -1
    private var watchedDirectoryPath: String?

    private init() {
        isICloudDriveAvailable = CloudSyncFolderEngine.isICloudDriveAvailable()
        if let saved = SyncPassphraseKeychain.load() {
            cachedPassphrase = saved
            hasSavedPassphrase = true
        }
        refreshFolderMetadata()
        updateIdleState()
    }

    var currentFolderURL: URL? {
        guard let path = AppSettingsStore.shared.data.cloudSyncFolderPath?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    var isEnabled: Bool {
        AppSettingsStore.shared.data.resolvedCloudSyncEnabled
    }

    func start() {
        wireLocalStoreObservers()
        refreshFolderMetadata()

        guard isEnabled else {
            stopWatching()
            state = .disabled
            return
        }

        if currentFolderURL == nil {
            stopWatching()
            state = .needsConfiguration("请选择同步目录")
            return
        }

        guard let _ = loadPassphraseIfNeeded() else {
            stopWatching()
            state = .needsConfiguration("请输入同步主密码")
            return
        }

        startWatchingCurrentFolder()
        syncNow(trigger: "启动同步")
    }

    func stop() {
        localDebounceWorkItem?.cancel()
        remoteDebounceWorkItem?.cancel()
        stopWatching()
    }

    func refreshFolderMetadata() {
        isICloudDriveAvailable = CloudSyncFolderEngine.isICloudDriveAvailable()
        if let folderURL = currentFolderURL {
            hasExistingRemoteVault = CloudSyncFolderEngine.hasExistingRemoteVault(in: folderURL)
        } else {
            hasExistingRemoteVault = false
        }
    }

    func setEnabled(_ enabled: Bool) {
        AppSettingsStore.shared.data.cloudSyncEnabled = enabled
        if enabled {
            if currentFolderURL == nil && CloudSyncFolderEngine.isICloudDriveAvailable() {
                let defaultURL = CloudSyncFolderEngine.defaultICloudDriveDirectoryURL()
                AppSettingsStore.shared.data.cloudSyncFolderPath = defaultURL.path
            }
            refreshFolderMetadata()
            start()
        } else {
            stopWatching()
            state = .disabled
        }
    }

    func useDefaultICloudDriveFolder() {
        let url = CloudSyncFolderEngine.defaultICloudDriveDirectoryURL()
        setSyncFolder(url)
    }

    func setSyncFolder(_ url: URL) {
        AppSettingsStore.shared.data.cloudSyncFolderPath = url.path
        lastKnownVaultDigest = nil
        refreshFolderMetadata()

        if isEnabled {
            if loadPassphraseIfNeeded() != nil {
                startWatchingCurrentFolder()
                syncNow(trigger: "切换目录")
            } else {
                stopWatching()
                state = .needsConfiguration("请输入同步主密码")
            }
        } else {
            updateIdleState()
        }
    }

    /// Validates/saves the user's E2EE passphrase into Keychain and triggers sync immediately.
    /// If an existing remote vault is present and the passphrase cannot decrypt it, the remote file is NEVER overwritten.
    func savePassphraseAndSync(_ rawPassphrase: String, enableSync: Bool = true) {
        let trimmed = rawPassphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            state = .error(CloudSyncError.missingPassphrase.localizedDescription)
            return
        }

        let previousPassphrase = cachedPassphrase
        cachedPassphrase = trimmed
        hasSavedPassphrase = true

        if enableSync {
            AppSettingsStore.shared.data.cloudSyncEnabled = true
            if currentFolderURL == nil && CloudSyncFolderEngine.isICloudDriveAvailable() {
                AppSettingsStore.shared.data.cloudSyncFolderPath = CloudSyncFolderEngine.defaultICloudDriveDirectoryURL().path
            }
        }
        refreshFolderMetadata()

        guard let folderURL = currentFolderURL else {
            _ = SyncPassphraseKeychain.save(trimmed)
            state = .needsConfiguration("请选择同步目录")
            return
        }

        performSync(
            folderURL: folderURL,
            passphrase: trimmed,
            forceRewriteRemote: false,
            onSuccess: { [weak self] in
                guard let self else { return }
                let status = SyncPassphraseKeychain.save(trimmed)
                if status != errSecSuccess {
                    NSLog("[InvokeCat] Keychain save warning: OSStatus \(status)")
                }
                self.hasSavedPassphrase = true
                self.startWatchingCurrentFolder()
            },
            onFailure: { [weak self] error in
                guard let self else { return }
                if case CloudSyncError.invalidPassphraseOrCorrupted = error {
                    // Roll back in-memory passphrase so we don't save a wrong password to Keychain
                    self.cachedPassphrase = previousPassphrase
                    self.hasSavedPassphrase = (previousPassphrase != nil)
                }
            }
        )
    }

    /// Re-encrypts the cloud vault using a brand-new passphrase.
    /// First verifies access if a remote vault exists (using current passphrase) or uses current local state if none exists.
    func rotatePassphrase(to newRawPassphrase: String) {
        let trimmedNew = newRawPassphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNew.isEmpty else {
            state = .error(CloudSyncError.missingPassphrase.localizedDescription)
            return
        }
        guard let folderURL = currentFolderURL else {
            state = .needsConfiguration("请选择同步目录")
            return
        }

        let oldPassphrase = loadPassphraseIfNeeded()
        if CloudSyncFolderEngine.hasExistingRemoteVault(in: folderURL), let oldPassphrase {
            // Pull & merge latest remote changes with old passphrase first, then re-encrypt with new passphrase
            performSync(
                folderURL: folderURL,
                passphrase: oldPassphrase,
                forceRewriteRemote: false,
                onSuccess: { [weak self] in
                    guard let self else { return }
                    self.writeReencryptedVault(folderURL: folderURL, newPassphrase: trimmedNew)
                },
                onFailure: nil
            )
        } else {
            writeReencryptedVault(folderURL: folderURL, newPassphrase: trimmedNew)
        }
    }

    func clearSavedPassphrase() {
        SyncPassphraseKeychain.delete()
        cachedPassphrase = nil
        hasSavedPassphrase = false
        stopWatching()
        if isEnabled {
            state = .needsConfiguration("请输入同步主密码")
        } else {
            state = .disabled
        }
    }

    func syncNow(trigger: String = "手动同步") {
        guard isEnabled else {
            state = .disabled
            return
        }
        guard let folderURL = currentFolderURL else {
            state = .needsConfiguration("请选择同步目录")
            return
        }
        guard let passphrase = loadPassphraseIfNeeded() else {
            state = .needsConfiguration("请输入同步主密码")
            return
        }

        performSync(folderURL: folderURL, passphrase: passphrase, forceRewriteRemote: false, onSuccess: nil, onFailure: nil)
    }

    func openSyncFolderInFinder() {
        guard let folderURL = currentFolderURL else { return }
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folderURL)
    }

    // MARK: - Internal Wiring & Sync Execution

    private func wireLocalStoreObservers() {
        AppSettingsStore.shared.onSyncableSettingsChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleLocalSync()
            }
        }
        SnippetStore.shared.onLocalSnippetsChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleLocalSync()
            }
        }
    }

    private func loadPassphraseIfNeeded() -> String? {
        if let cachedPassphrase, !cachedPassphrase.isEmpty {
            return cachedPassphrase
        }
        if let loaded = SyncPassphraseKeychain.load() {
            cachedPassphrase = loaded
            hasSavedPassphrase = true
            return loaded
        }
        hasSavedPassphrase = false
        return nil
    }

    private func updateIdleState() {
        guard isEnabled else {
            state = .disabled
            return
        }
        if currentFolderURL == nil {
            state = .needsConfiguration("请选择同步目录")
        } else if !hasSavedPassphrase {
            state = .needsConfiguration("请输入同步主密码")
        } else if let lastSyncedAt {
            state = .synced(lastSyncedAt)
        } else {
            state = .needsConfiguration("等待首次同步")
        }
    }

    private func scheduleLocalSync() {
        guard isEnabled, currentFolderURL != nil, loadPassphraseIfNeeded() != nil else { return }
        localDebounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.syncNow(trigger: "本地变更")
            }
        }
        localDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func scheduleRemoteCheck() {
        guard isEnabled, let folderURL = currentFolderURL, loadPassphraseIfNeeded() != nil else { return }
        remoteDebounceWorkItem?.cancel()
        let expectedDigest = lastKnownVaultDigest
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.syncQueue.async { [weak self] in
                if CloudSyncFolderEngine.hasConflictOrPendingVaultFiles(in: folderURL) {
                    Task { @MainActor [weak self] in
                        self?.syncNow(trigger: "云端变更")
                    }
                    return
                }
                let currentDigest = CloudSyncFolderEngine.currentCanonicalVaultDigest(in: folderURL)
                let hasConflictsOrChanges: Bool = {
                    if currentDigest == nil {
                        return CloudSyncFolderEngine.hasExistingRemoteVault(in: folderURL)
                    }
                    return currentDigest != expectedDigest
                }()
                if hasConflictsOrChanges {
                    Task { @MainActor [weak self] in
                        self?.syncNow(trigger: "云端变更")
                    }
                }
            }
        }
        remoteDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func buildLocalPayload() -> CloudSyncPayload {
        let settings = AppSettingsStore.shared.data
        let snippets = SnippetStore.shared.items
        let tombstones = SnippetStore.shared.deletedTombstones
        return CloudSyncPayload(
            settings: settings.extractSyncableSettings(),
            settingsUpdatedAt: settings.resolvedSyncableSettingsUpdatedAt,
            snippets: snippets,
            deletedSnippetTombstones: tombstones
        )
    }

    private func writeReencryptedVault(folderURL: URL, newPassphrase: String) {
        let localPayload = buildLocalPayload()
        let deviceID = AppSettingsStore.shared.data.cloudSyncDeviceID ?? UUID().uuidString
        let deviceName = Host.current().localizedName ?? "Mac"

        isSyncInFlight = true
        state = .syncing

        syncQueue.async { [weak self] in
            do {
                let now = Date()
                let digest = try CloudSyncFolderEngine.writeEncryptedVault(
                    payload: localPayload,
                    to: folderURL,
                    passphrase: newPassphrase,
                    deviceID: deviceID,
                    deviceName: deviceName,
                    now: now
                )

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncInFlight = false
                    self.cachedPassphrase = newPassphrase
                    self.hasSavedPassphrase = true
                    _ = SyncPassphraseKeychain.save(newPassphrase)
                    self.lastKnownVaultDigest = digest
                    self.lastSyncedAt = now
                    self.hasExistingRemoteVault = true
                    self.lastSummary = "已使用新密码重新加密并上传（\(localPayload.snippets.count) 条常用词 + 偏好设置）"
                    self.state = .synced(now)
                    self.startWatchingCurrentFolder()
                }
            } catch {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncInFlight = false
                    self.state = .error(error.localizedDescription)
                }
            }
        }
    }

    private func performSync(
        folderURL: URL,
        passphrase: String,
        forceRewriteRemote: Bool,
        onSuccess: (() -> Void)?,
        onFailure: ((Error) -> Void)?
    ) {
        if isSyncInFlight {
            pendingFollowUpSync = true
            return
        }

        isSyncInFlight = true
        pendingFollowUpSync = false
        state = .syncing

        let localPayload = buildLocalPayload()
        let deviceID = AppSettingsStore.shared.data.cloudSyncDeviceID ?? UUID().uuidString
        let deviceName = Host.current().localizedName ?? "Mac"

        syncQueue.async { [weak self] in
            do {
                let result = try CloudSyncFolderEngine.synchronize(
                    folderURL: folderURL,
                    passphrase: passphrase,
                    deviceID: deviceID,
                    deviceName: deviceName,
                    localPayload: localPayload,
                    forceRewriteRemote: forceRewriteRemote
                )

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncInFlight = false
                    self.lastKnownVaultDigest = result.vaultDigest
                    self.lastSyncedAt = result.syncedAt
                    self.hasExistingRemoteVault = true

                    let currentLocalPayload = self.buildLocalPayload()
                    let finalMergedPayload: CloudSyncPayload
                    let shouldApplySettings: Bool
                    let shouldApplySnippets: Bool

                    if currentLocalPayload != localPayload {
                        // Local state mutated while background sync was in flight: re-merge instead of overwriting!
                        let remerged = CloudSyncMerger.mergePayloads(
                            local: currentLocalPayload,
                            remote: result.mergedPayload,
                            now: result.syncedAt
                        )
                        finalMergedPayload = remerged.mergedPayload
                        shouldApplySettings = remerged.localSettingsChanged
                        shouldApplySnippets = remerged.localSnippetsChanged
                        if remerged.remoteNeedsWrite {
                            self.pendingFollowUpSync = true
                        }
                    } else {
                        finalMergedPayload = result.mergedPayload
                        shouldApplySettings = result.localSettingsChanged
                        shouldApplySnippets = result.localSnippetsChanged
                    }

                    if shouldApplySettings {
                        AppSettingsStore.shared.applyRemoteSyncableSettings(
                            finalMergedPayload.settings,
                            updatedAt: finalMergedPayload.settingsUpdatedAt
                        )
                        self.onRemoteSettingsApplied?()
                    }

                    if shouldApplySnippets {
                        SnippetStore.shared.applyRemoteMerge(
                            items: finalMergedPayload.snippets,
                            deletedTombstones: finalMergedPayload.deletedSnippetTombstones
                        )
                    }

                    var details: [String] = [
                        "\(finalMergedPayload.snippets.count) 条常用词",
                        "偏好设置"
                    ]
                    if result.deduplicatedSnippetCount > 0 {
                        details.append("已自动合并去重 \(result.deduplicatedSnippetCount) 条重复项")
                    }
                    if result.mergedConflictFileCount > 0 {
                        details.append("已自动合并 \(result.mergedConflictFileCount) 个冲突副本")
                    }
                    self.lastSummary = details.joined(separator: " · ")
                    self.state = .synced(result.syncedAt)

                    onSuccess?()

                    if self.pendingFollowUpSync {
                        self.pendingFollowUpSync = false
                        self.syncNow(trigger: "跟进同步")
                    }
                }
            } catch {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isSyncInFlight = false
                    self.state = .error(error.localizedDescription)
                    self.refreshFolderMetadata()
                    onFailure?(error)

                    // If iCloud Drive just started downloading a placeholder, auto-retry shortly
                    if case CloudSyncError.downloadingFromICloud = error {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                            self?.syncNow(trigger: "iCloud 下载重试")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Directory Watching & Polling

    private func startWatchingCurrentFolder() {
        guard let folderURL = currentFolderURL else {
            stopWatching()
            return
        }

        if watchedDirectoryPath == folderURL.path && directoryWatcher != nil && pollTimer != nil {
            return
        }

        stopWatching()

        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)

        let fd = open(folderURL.path, O_EVTONLY)
        if fd >= 0 {
            watchedDirectoryFD = fd
            watchedDirectoryPath = folderURL.path
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .extend, .attrib],
                queue: syncQueue
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleRemoteCheck()
                }
            }
            source.setCancelHandler {
                close(fd)
            }
            directoryWatcher = source
            source.resume()
        }

        // Fallback periodic check every 30s (handles iCloud Drive silent materialization / eviction updates)
        let timer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRemoteCheck()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopWatching() {
        pollTimer?.invalidate()
        pollTimer = nil

        if let watcher = directoryWatcher {
            watcher.cancel()
            directoryWatcher = nil
            watchedDirectoryFD = -1
            watchedDirectoryPath = nil
        } else if watchedDirectoryFD >= 0 {
            close(watchedDirectoryFD)
            watchedDirectoryFD = -1
            watchedDirectoryPath = nil
        }
    }
}
