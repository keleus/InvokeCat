import CommonCrypto
import CryptoKit
import Foundation

// MARK: - Sync Errors

public enum CloudSyncError: LocalizedError, Equatable, Sendable {
    case missingSyncFolder
    case syncFolderUnavailable(String)
    case missingPassphrase
    case invalidPassphraseOrCorrupted
    case unsupportedFormatVersion(Int)
    case downloadingFromICloud
    case keyDerivationFailed
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingSyncFolder:
            return "尚未选择同步文件夹"
        case .syncFolderUnavailable(let path):
            return "无法访问同步文件夹：\(path)"
        case .missingPassphrase:
            return "尚未设置端到端加密同步密码"
        case .invalidPassphraseOrCorrupted:
            return "同步密码不正确，或云端同步文件已损坏（为保护数据，未覆盖云端文件）"
        case .unsupportedFormatVersion(let version):
            return "云端同步文件版本（v\(version)）高于当前客户端，请更新 InvokeCat 后再同步"
        case .downloadingFromICloud:
            return "正在从 iCloud Drive 下载云端同步文件，请稍后重试"
        case .keyDerivationFailed:
            return "端到端加密密钥派生失败"
        case .ioFailed(let detail):
            return "读写同步文件失败：\(detail)"
        }
    }
}

// MARK: - Syncable Settings Projection

/// Explicitly captures ONLY cross-device syncable settings.
/// Intentionally EXCLUDES:
/// - Input source auto-switching rules (`inputSourceSwitchingEnabled`, `inputSourceRules`, `defaultInputSourceID`, `hasMigratedInputPrimary`)
/// - Clipboard history & images (never stored in AppSettingsData and never synced)
/// - Machine-local state (`hasCompletedOnboarding`, local cloud sync paths, schema version)
public struct SyncableSettingsPayload: Codable, Equatable, Sendable {
    // Appearance
    public var surfaceStyle: WindowSurfaceStyle

    // Hotkeys
    public var launcherHotKey: HotKeyCombo
    public var clipboardHotKey: HotKeyCombo

    // Clipboard preferences (settings only, NOT clipboard history)
    public var clipboardEnabled: Bool
    public var clipboardMaxItems: Int
    public var clipboardRetentionPeriod: ClipboardRetentionPeriod?
    public var clipboardAutoPaste: Bool

    // Selection (划词)
    public var selectionEnabled: Bool
    public var selectionTriggerMode: SelectionTriggerMode
    public var selectionMouseButton: SelectionMouseButton
    public var selectionLongPressMs: Int
    public var selectionHotKey: HotKeyCombo
    public var selectionHoverToTrigger: Bool
    public var selectionUseCmdCFallback: Bool
    public var showBubbleForSameLanguage: Bool
    public var selectionAllowSameLanguage: Bool?
    public var excludedBundleIDs: [String]

    // Target language override
    public var targetLanguageOverride: String

    // Translation channels & sensitive API keys (encrypted inside E2EE envelope)
    public var dictionaryEnabled: Bool
    public var bilibiliEnabled: Bool
    public var bilibiliModel: BilibiliTranslateModel
    public var googleEnabled: Bool
    public var googleOfficialAPIKey: String
    public var translationChannelOrder: [String]
    public var llmChannels: [LLMChannelConfig]

    public init(from settings: AppSettingsData) {
        self.surfaceStyle = settings.resolvedSurfaceStyle
        self.launcherHotKey = settings.launcherHotKey
        self.clipboardHotKey = settings.clipboardHotKey
        self.clipboardEnabled = settings.clipboardEnabled
        self.clipboardMaxItems = settings.clipboardMaxItems
        self.clipboardRetentionPeriod = settings.resolvedClipboardRetentionPeriod
        self.clipboardAutoPaste = settings.clipboardAutoPaste
        self.selectionEnabled = settings.selectionEnabled
        self.selectionTriggerMode = settings.resolvedTriggerMode
        self.selectionMouseButton = settings.resolvedSelectionMouseButton
        self.selectionLongPressMs = settings.resolvedSelectionLongPressMs
        self.selectionHotKey = settings.resolvedSelectionHotKey
        self.selectionHoverToTrigger = settings.resolvedHoverToTrigger
        self.selectionUseCmdCFallback = settings.selectionUseCmdCFallback
        self.showBubbleForSameLanguage = settings.showBubbleForSameLanguage
        self.selectionAllowSameLanguage = settings.resolvedSelectionAllowSameLanguage
        self.excludedBundleIDs = settings.excludedBundleIDs
        self.targetLanguageOverride = settings.targetLanguageOverride
        self.dictionaryEnabled = settings.dictionaryEnabled
        self.bilibiliEnabled = settings.resolvedBilibiliEnabled
        self.bilibiliModel = settings.resolvedBilibiliModel
        self.googleEnabled = settings.googleEnabled
        self.googleOfficialAPIKey = settings.googleOfficialAPIKey
        self.translationChannelOrder = settings.translationChannelOrder ?? ["bilibili", "google", "systemDictionary"]
        self.llmChannels = settings.resolvedLLMChannels
    }

    /// Applies syncable fields onto an existing `AppSettingsData`, preserving all local-only fields
    /// (such as input source switching rules, onboarding flag, and local sync folder settings).
    public func apply(to target: inout AppSettingsData) {
        target.surfaceStyle = surfaceStyle
        target.launcherHotKey = launcherHotKey
        target.clipboardHotKey = clipboardHotKey
        target.clipboardEnabled = clipboardEnabled
        target.clipboardMaxItems = clipboardMaxItems
        target.clipboardRetentionPeriod = clipboardRetentionPeriod ?? .forever
        target.clipboardAutoPaste = clipboardAutoPaste
        target.selectionEnabled = selectionEnabled
        target.selectionTriggerMode = selectionTriggerMode
        target.selectionMouseButton = selectionMouseButton
        target.selectionLongPressMs = selectionLongPressMs
        target.selectionHotKey = selectionHotKey
        target.selectionHoverToTrigger = selectionHoverToTrigger
        target.selectionUseCmdCFallback = selectionUseCmdCFallback
        target.showBubbleForSameLanguage = showBubbleForSameLanguage
        target.selectionAllowSameLanguage = selectionAllowSameLanguage ?? false
        target.excludedBundleIDs = excludedBundleIDs
        target.targetLanguageOverride = targetLanguageOverride
        target.dictionaryEnabled = dictionaryEnabled
        target.bilibiliEnabled = bilibiliEnabled
        target.bilibiliModel = bilibiliModel
        target.googleEnabled = googleEnabled
        target.googleOfficialAPIKey = googleOfficialAPIKey
        target.translationChannelOrder = translationChannelOrder
        target.llmChannels = llmChannels
    }
}

// MARK: - Encrypted Sync Payload & Envelope

public struct CloudSyncPayload: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var settings: SyncableSettingsPayload
    public var settingsUpdatedAt: Date
    public var snippets: [SnippetItem]
    public var deletedSnippetTombstones: [UUID: Date]

    public init(
        schemaVersion: Int = CloudSyncPayload.currentSchemaVersion,
        settings: SyncableSettingsPayload,
        settingsUpdatedAt: Date,
        snippets: [SnippetItem],
        deletedSnippetTombstones: [UUID: Date]
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.settingsUpdatedAt = settingsUpdatedAt
        self.snippets = snippets
        self.deletedSnippetTombstones = deletedSnippetTombstones
    }
}

/// On-disk JSON wrapper stored in the sync folder (`invokecat-sync.vault`).
/// Contains ONLY non-sensitive header metadata + salt + AES-256-GCM ciphertext.
public struct CloudSyncEnvelope: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 1
    public static let defaultKDF = "pbkdf2-hmac-sha256"

    public var formatVersion: Int
    public var kdf: String
    public var iterations: Int
    public var salt: Data
    public var updatedAt: Date
    public var deviceID: String
    public var deviceName: String
    public var ciphertext: Data

    public init(
        formatVersion: Int = CloudSyncEnvelope.currentFormatVersion,
        kdf: String = CloudSyncEnvelope.defaultKDF,
        iterations: Int,
        salt: Data,
        updatedAt: Date,
        deviceID: String,
        deviceName: String,
        ciphertext: Data
    ) {
        self.formatVersion = formatVersion
        self.kdf = kdf
        self.iterations = iterations
        self.salt = salt
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.ciphertext = ciphertext
    }
}

// MARK: - End-to-End Encryption (PBKDF2-HMAC-SHA256 + AES-256-GCM)

public enum CloudSyncCrypto {
    public static let defaultIterations = 200_000
    public static let saltLength = 32
    public static let keyLength = 32

    public static func deriveKey(
        passphrase: String,
        salt: Data,
        iterations: Int = defaultIterations
    ) throws -> SymmetricKey {
        let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CloudSyncError.missingPassphrase
        }
        let passwordData = Data(trimmed.utf8)
        var derivedBytes = [UInt8](repeating: 0, count: keyLength)
        let iterCount = UInt32(max(10_000, iterations))

        let status: CCCryptorStatus = derivedBytes.withUnsafeMutableBytes { derivedPtr in
            salt.withUnsafeBytes { saltPtr in
                passwordData.withUnsafeBytes { passwordPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordPtr.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterCount,
                        derivedPtr.bindMemory(to: UInt8.self).baseAddress,
                        keyLength
                    )
                }
            }
        }

        guard status == kCCSuccess else {
            throw CloudSyncError.keyDerivationFailed
        }
        return SymmetricKey(data: Data(derivedBytes))
    }

    public static func encryptPayload(
        _ payload: CloudSyncPayload,
        passphrase: String,
        deviceID: String,
        deviceName: String,
        iterations: Int = defaultIterations,
        now: Date = Date()
    ) throws -> CloudSyncEnvelope {
        let salt = SnippetVaultCrypto.randomSalt(bytes: saltLength)
        let key = try deriveKey(passphrase: passphrase, salt: salt, iterations: iterations)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let plaintext = try encoder.encode(payload)

        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw CloudSyncError.ioFailed("AES-256-GCM 封装失败")
        }

        return CloudSyncEnvelope(
            formatVersion: CloudSyncEnvelope.currentFormatVersion,
            kdf: CloudSyncEnvelope.defaultKDF,
            iterations: iterations,
            salt: salt,
            updatedAt: now,
            deviceID: deviceID,
            deviceName: deviceName,
            ciphertext: combined
        )
    }

    public static func decryptPayload(
        from envelope: CloudSyncEnvelope,
        passphrase: String
    ) throws -> CloudSyncPayload {
        guard envelope.formatVersion <= CloudSyncEnvelope.currentFormatVersion else {
            throw CloudSyncError.unsupportedFormatVersion(envelope.formatVersion)
        }
        let key = try deriveKey(
            passphrase: passphrase,
            salt: envelope.salt,
            iterations: envelope.iterations
        )
        do {
            let box = try AES.GCM.SealedBox(combined: envelope.ciphertext)
            let plaintext = try AES.GCM.open(box, using: key)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CloudSyncPayload.self, from: plaintext)
        } catch {
            throw CloudSyncError.invalidPassphraseOrCorrupted
        }
    }

    /// Generates a strong human-readable recovery passphrase such as `CAT-7K4M-9X2P-Q8RN-3W5V`.
    public static func generateRecoveryPassphrase() -> String {
        let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        var randomBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        let chars = randomBytes.map { alphabet[Int($0) % alphabet.count] }
        let groups = stride(from: 0, to: chars.count, by: 4).map { idx in
            String(chars[idx..<min(idx + 4, chars.count)])
        }
        return "CAT-" + groups.joined(separator: "-")
    }
}

// MARK: - Deterministic Per-Item Merge Engine

public struct CloudSyncMergeResult: Equatable, Sendable {
    public let mergedPayload: CloudSyncPayload
    public let localSettingsChanged: Bool
    public let localSnippetsChanged: Bool
    public let remoteNeedsWrite: Bool
    public let deduplicatedSnippetCount: Int
}

public enum CloudSyncMerger {
    /// Retention window for soft-delete tombstones (180 days).
    public static let tombstoneRetentionSeconds: TimeInterval = 180 * 24 * 3600

    /// Truncates sub-second fractional precision to whole seconds to match ISO-8601 wire serialization,
    /// preventing spurious remote rewrites and same-second tombstone resurrection.
    public static func normalizedTimestamp(_ date: Date) -> Date {
        if date == .distantPast || date == .distantFuture {
            return date
        }
        return Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    public static func pruneTombstones(_ tombstones: [UUID: Date], now: Date = Date()) -> [UUID: Date] {
        let cutoff = normalizedTimestamp(now).addingTimeInterval(-tombstoneRetentionSeconds)
        var pruned: [UUID: Date] = [:]
        for (id, date) in tombstones {
            let normalized = normalizedTimestamp(date)
            if normalized >= cutoff {
                if let existing = pruned[id] {
                    pruned[id] = max(existing, normalized)
                } else {
                    pruned[id] = normalized
                }
            }
        }
        return pruned
    }

    public static func normalizeSnippets(_ items: [SnippetItem]) -> [SnippetItem] {
        items.map { normalizedSnippet($0) }
    }

    /// Deduplicates a single snippet list by both `id` and normalized `content`,
    /// recording tombstones for absorbed duplicate IDs so other devices converge cleanly.
    public static func deduplicateSnippets(
        _ items: [SnippetItem],
        tombstones: [UUID: Date],
        now: Date = Date()
    ) -> (items: [SnippetItem], tombstones: [UUID: Date], removedDuplicateCount: Int) {
        let normalizedNow = normalizedTimestamp(now)
        var byID: [UUID: SnippetItem] = [:]
        var removedCount = 0

        for item in items {
            let normalized = normalizedSnippet(item)
            if let existing = byID[normalized.id] {
                byID[normalized.id] = mergeSameID(existing, normalized)
                removedCount += 1
            } else {
                byID[normalized.id] = normalized
            }
        }

        var workingTombstones = pruneTombstones(tombstones, now: normalizedNow)
        let dedupResult = deduplicateByContent(
            Array(byID.values),
            tombstones: workingTombstones,
            now: normalizedNow
        )
        workingTombstones = dedupResult.tombstones
        removedCount += dedupResult.removedDuplicateCount

        return (
            items: canonicalSort(dedupResult.items),
            tombstones: pruneTombstones(workingTombstones, now: normalizedNow),
            removedDuplicateCount: removedCount
        )
    }

    public static func mergeSnippets(
        localItems: [SnippetItem],
        localTombstones: [UUID: Date],
        remoteItems: [SnippetItem],
        remoteTombstones: [UUID: Date],
        now: Date = Date()
    ) -> (items: [SnippetItem], tombstones: [UUID: Date]) {
        let detailed = mergeSnippetsDetailed(
            localItems: localItems,
            localTombstones: localTombstones,
            remoteItems: remoteItems,
            remoteTombstones: remoteTombstones,
            now: now
        )
        return (detailed.items, detailed.tombstones)
    }

    public static func mergeSnippetsDetailed(
        localItems: [SnippetItem],
        localTombstones: [UUID: Date],
        remoteItems: [SnippetItem],
        remoteTombstones: [UUID: Date],
        now: Date = Date()
    ) -> (items: [SnippetItem], tombstones: [UUID: Date], deduplicatedCount: Int) {
        let normalizedNow = normalizedTimestamp(now)

        var localMap: [UUID: SnippetItem] = [:]
        var duplicateCount = 0
        for item in localItems {
            let normalized = normalizedSnippet(item)
            if let existing = localMap[normalized.id] {
                localMap[normalized.id] = mergeSameID(existing, normalized)
                duplicateCount += 1
            } else {
                localMap[normalized.id] = normalized
            }
        }

        var remoteMap: [UUID: SnippetItem] = [:]
        for item in remoteItems {
            let normalized = normalizedSnippet(item)
            if let existing = remoteMap[normalized.id] {
                remoteMap[normalized.id] = mergeSameID(existing, normalized)
                duplicateCount += 1
            } else {
                remoteMap[normalized.id] = normalized
            }
        }

        let normLocalTombstones = localTombstones.mapValues { normalizedTimestamp($0) }
        let normRemoteTombstones = remoteTombstones.mapValues { normalizedTimestamp($0) }

        var allIDs = Set<UUID>()
        allIDs.formUnion(localMap.keys)
        allIDs.formUnion(remoteMap.keys)
        allIDs.formUnion(normLocalTombstones.keys)
        allIDs.formUnion(normRemoteTombstones.keys)

        var liveItems: [SnippetItem] = []
        var mergedTombstones: [UUID: Date] = [:]

        for id in allIDs {
            let localItem = localMap[id]
            let remoteItem = remoteMap[id]
            let localDel = normLocalTombstones[id]
            let remoteDel = normRemoteTombstones[id]

            let latestDeletion: Date?
            switch (localDel, remoteDel) {
            case let (l?, r?): latestDeletion = max(l, r)
            case let (l?, nil): latestDeletion = l
            case let (nil, r?): latestDeletion = r
            case (nil, nil): latestDeletion = nil
            }

            let winningItem: SnippetItem?
            switch (localItem, remoteItem) {
            case let (l?, r?):
                winningItem = mergeSameID(l, r)
            case let (l?, nil):
                winningItem = l
            case let (nil, r?):
                winningItem = r
            case (nil, nil):
                winningItem = nil
            }

            if let deletion = latestDeletion {
                if let item = winningItem, item.updatedAt > deletion {
                    // Item was updated/re-created strictly after the deletion tombstone
                    liveItems.append(item)
                } else {
                    mergedTombstones[id] = deletion
                }
            } else if let item = winningItem {
                liveItems.append(item)
            }
        }

        // Stage 2: Cross-device content deduplication for items with distinct UUIDs
        // (e.g. when two Macs independently added the same snippet before enabling Cloud Sync).
        let dedupResult = deduplicateByContent(
            liveItems,
            tombstones: mergedTombstones,
            now: normalizedNow
        )
        duplicateCount += dedupResult.removedDuplicateCount

        let sortedItems = canonicalSort(dedupResult.items)
        return (
            items: sortedItems,
            tombstones: pruneTombstones(dedupResult.tombstones, now: normalizedNow),
            deduplicatedCount: duplicateCount
        )
    }

    public static func mergePayloads(
        local: CloudSyncPayload,
        remote: CloudSyncPayload,
        now: Date = Date()
    ) -> CloudSyncMergeResult {
        let normalizedNow = normalizedTimestamp(now)
        let mergedSnippetsResult = mergeSnippetsDetailed(
            localItems: local.snippets,
            localTombstones: local.deletedSnippetTombstones,
            remoteItems: remote.snippets,
            remoteTombstones: remote.deletedSnippetTombstones,
            now: normalizedNow
        )

        let localSettingsDate = normalizedTimestamp(local.settingsUpdatedAt)
        let remoteSettingsDate = normalizedTimestamp(remote.settingsUpdatedAt)

        let chosenSettings: SyncableSettingsPayload
        let chosenSettingsDate: Date
        let localSettingsChanged: Bool

        if remoteSettingsDate > localSettingsDate {
            chosenSettings = remote.settings
            chosenSettingsDate = remoteSettingsDate
            localSettingsChanged = (remote.settings != local.settings) || (remoteSettingsDate != localSettingsDate)
        } else {
            chosenSettings = local.settings
            chosenSettingsDate = localSettingsDate
            localSettingsChanged = false
        }

        let merged = CloudSyncPayload(
            schemaVersion: CloudSyncPayload.currentSchemaVersion,
            settings: chosenSettings,
            settingsUpdatedAt: chosenSettingsDate,
            snippets: mergedSnippetsResult.items,
            deletedSnippetTombstones: mergedSnippetsResult.tombstones
        )

        let normalizedLocalSnippets = normalizeSnippets(local.snippets)
        let normalizedRemoteSnippets = normalizeSnippets(remote.snippets)

        let localSnippetsChanged =
            (merged.snippets != normalizedLocalSnippets) ||
            (merged.deletedSnippetTombstones != pruneTombstones(local.deletedSnippetTombstones, now: normalizedNow))

        let remoteNeedsWrite =
            (merged.settings != remote.settings) ||
            (merged.settingsUpdatedAt != remoteSettingsDate) ||
            (merged.snippets != normalizedRemoteSnippets) ||
            (merged.deletedSnippetTombstones != pruneTombstones(remote.deletedSnippetTombstones, now: normalizedNow))

        return CloudSyncMergeResult(
            mergedPayload: merged,
            localSettingsChanged: localSettingsChanged,
            localSnippetsChanged: localSnippetsChanged,
            remoteNeedsWrite: remoteNeedsWrite,
            deduplicatedSnippetCount: mergedSnippetsResult.deduplicatedCount
        )
    }

    // MARK: - Private Merge & Deduplication Helpers

    private static func normalizedSnippet(_ item: SnippetItem) -> SnippetItem {
        var copy = item
        copy.updatedAt = normalizedTimestamp(item.updatedAt)
        return copy
    }

    private static func mergeSameID(_ lhs: SnippetItem, _ rhs: SnippetItem) -> SnippetItem {
        let l = normalizedSnippet(lhs)
        let r = normalizedSnippet(rhs)
        var chosen: SnippetItem
        if l.updatedAt > r.updatedAt {
            chosen = l
        } else if r.updatedAt > l.updatedAt {
            chosen = r
        } else {
            // Deterministic tie-breaker when timestamps are identical
            chosen = (l.title, l.keyword, l.content, l.isPinned ? 1 : 0, l.isSensitive ? 1 : 0)
                >= (r.title, r.keyword, r.content, r.isPinned ? 1 : 0, r.isSensitive ? 1 : 0) ? l : r
        }
        chosen.useCount = max(l.useCount, r.useCount)
        return chosen
    }

    private static func isPreferredDuplicateCandidate(_ lhs: SnippetItem, over rhs: SnippetItem) -> Bool {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt
        }
        let lhsHasTitle = !lhs.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let rhsHasTitle = !rhs.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if lhsHasTitle != rhsHasTitle {
            return lhsHasTitle
        }
        let lhsHasKeyword = !lhs.keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let rhsHasKeyword = !rhs.keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if lhsHasKeyword != rhsHasKeyword {
            return lhsHasKeyword
        }
        if lhs.useCount != rhs.useCount {
            return lhs.useCount > rhs.useCount
        }
        if lhs.isPinned != rhs.isPinned {
            return lhs.isPinned
        }
        if (lhs.title, lhs.keyword, lhs.content) != (rhs.title, rhs.keyword, rhs.content) {
            return (lhs.title, lhs.keyword, lhs.content) > (rhs.title, rhs.keyword, rhs.content)
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func deduplicateByContent(
        _ items: [SnippetItem],
        tombstones: [UUID: Date],
        now: Date
    ) -> (items: [SnippetItem], tombstones: [UUID: Date], removedDuplicateCount: Int) {
        var groupedByContent: [String: [SnippetItem]] = [:]
        var emptyContentItems: [SnippetItem] = []

        for item in items {
            let key = item.normalizedContent
            if key.isEmpty {
                emptyContentItems.append(item)
            } else {
                groupedByContent[key, default: []].append(item)
            }
        }

        var resultItems: [SnippetItem] = emptyContentItems
        var updatedTombstones = tombstones
        var removedCount = 0

        for group in groupedByContent.values {
            guard group.count > 1 else {
                if let sole = group.first {
                    resultItems.append(sole)
                }
                continue
            }

            let ordered = group.sorted { isPreferredDuplicateCandidate($0, over: $1) }
            var winner = ordered[0]

            for loser in ordered.dropFirst() {
                winner.useCount = max(winner.useCount, loser.useCount)
                winner.isPinned = winner.isPinned || loser.isPinned
                if winner.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let loserTitle = loser.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !loserTitle.isEmpty {
                        winner.title = loserTitle
                    }
                }
                if winner.keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let loserKeyword = loser.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !loserKeyword.isEmpty {
                        winner.keyword = loserKeyword
                    }
                }
                if winner.updatedAt == loser.updatedAt {
                    winner.isSensitive = winner.isSensitive || loser.isSensitive
                }

                // Record a tombstone for the absorbed duplicate UUID so other devices
                // (including older versions or devices syncing after edits) retire it cleanly.
                let tombstoneDate = normalizedTimestamp(max(now, max(loser.updatedAt, winner.updatedAt)))
                if let existing = updatedTombstones[loser.id] {
                    updatedTombstones[loser.id] = max(existing, tombstoneDate)
                } else {
                    updatedTombstones[loser.id] = tombstoneDate
                }
                removedCount += 1
            }

            resultItems.append(winner)
        }

        return (resultItems, updatedTombstones, removedCount)
    }

    private static func canonicalSort(_ items: [SnippetItem]) -> [SnippetItem] {
        items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.useCount != rhs.useCount { return lhs.useCount > rhs.useCount }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - Folder Sync Engine (iCloud Drive / Custom Folder)

public struct CloudSyncFolderResult: Equatable, Sendable {
    public let mergedPayload: CloudSyncPayload
    public let localSettingsChanged: Bool
    public let localSnippetsChanged: Bool
    public let wroteRemoteVault: Bool
    public let mergedConflictFileCount: Int
    public let deduplicatedSnippetCount: Int
    public let vaultDigest: String
    public let syncedAt: Date
}

public enum CloudSyncFolderEngine {
    public static let canonicalVaultFilename = "invokecat-sync.vault"
    private static let vaultBaseName = "invokecat-sync"
    private static let vaultExtension = "vault"

    /// Default iCloud Drive directory for InvokeCat (no paid Apple Developer entitlement needed on non-sandboxed macOS apps).
    public static func defaultICloudDriveDirectoryURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        iCloudDriveRootURL(homeDirectory: homeDirectory)
            .appendingPathComponent("InvokeCat", isDirectory: true)
    }

    public static func iCloudDriveRootURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
    }

    public static func isICloudDriveAvailable(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        var isDir: ObjCBool = false
        let root = iCloudDriveRootURL(homeDirectory: homeDirectory)
        return FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir) && isDir.boolValue
    }

    public static func canonicalVaultURL(in folderURL: URL) -> URL {
        folderURL.appendingPathComponent(canonicalVaultFilename)
    }

    /// Returns whether the folder already contains an encrypted InvokeCat sync vault (including an undownloaded `.icloud` placeholder).
    public static func hasExistingRemoteVault(in folderURL: URL) -> Bool {
        let fm = FileManager.default
        let canonical = canonicalVaultURL(in: folderURL)
        if fm.fileExists(atPath: canonical.path) {
            return true
        }
        let placeholder = folderURL.appendingPathComponent(".\(canonicalVaultFilename).icloud")
        if fm.fileExists(atPath: placeholder.path) {
            return true
        }
        guard let entries = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil) else {
            return false
        }
        return entries.contains { url in
            isMatchingVaultFilename(url.lastPathComponent)
        }
    }

    /// Synchronizes local state with the encrypted vault(s) in `folderURL`.
    /// - Coordinates file access via `NSFileCoordinator` for iCloud Drive compatibility.
    /// - Triggers iCloud Drive download if placeholder `.icloud` files are encountered.
    /// - Automatically discovers, decrypts, and merges conflict copies (e.g. `invokecat-sync 2.vault`).
    /// - NEVER overwrites existing cloud data when passphrase verification fails.
    public static func synchronize(
        folderURL: URL,
        passphrase: String,
        deviceID: String,
        deviceName: String,
        localPayload: CloudSyncPayload,
        forceRewriteRemote: Bool = false,
        iterations: Int = CloudSyncCrypto.defaultIterations,
        now: Date = Date()
    ) throws -> CloudSyncFolderResult {
        let trimmedPass = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPass.isEmpty else {
            throw CloudSyncError.missingPassphrase
        }

        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            throw CloudSyncError.syncFolderUnavailable(folderURL.path)
        }

        // 1. Trigger download for any undownloaded iCloud Drive placeholder files
        let pendingDownload = try triggerICloudDownloadsIfNeeded(in: folderURL)
        if pendingDownload {
            throw CloudSyncError.downloadingFromICloud
        }

        // 2. Discover canonical vault + any conflict copies
        let canonicalURL = canonicalVaultURL(in: folderURL)
        let vaultFiles = discoverVaultFiles(in: folderURL)

        var remotePayloads: [(url: URL, payload: CloudSyncPayload, rawData: Data)] = []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        for fileURL in vaultFiles {
            let rawData = try coordinatedRead(at: fileURL)
            guard !rawData.isEmpty else { continue }
            let envelope: CloudSyncEnvelope
            do {
                envelope = try decoder.decode(CloudSyncEnvelope.self, from: rawData)
            } catch {
                throw CloudSyncError.invalidPassphraseOrCorrupted
            }
            let decrypted = try CloudSyncCrypto.decryptPayload(from: envelope, passphrase: trimmedPass)
            remotePayloads.append((url: fileURL, payload: decrypted, rawData: rawData))
        }

        // 3. Merge all remote payloads with local payload
        var workingPayload = localPayload
        var localSettingsChanged = false
        var localSnippetsChanged = false
        var deduplicatedSnippetCount = 0
        var remoteNeedsWrite = forceRewriteRemote || remotePayloads.isEmpty

        if let firstRemote = remotePayloads.first {
            // Merge all remote payloads together first if conflict copies exist
            var combinedRemote = firstRemote.payload
            for extra in remotePayloads.dropFirst() {
                let extraMerge = CloudSyncMerger.mergePayloads(local: combinedRemote, remote: extra.payload, now: now)
                combinedRemote = extraMerge.mergedPayload
                deduplicatedSnippetCount += extraMerge.deduplicatedSnippetCount
                remoteNeedsWrite = true
            }

            let mergeResult = CloudSyncMerger.mergePayloads(local: localPayload, remote: combinedRemote, now: now)
            workingPayload = mergeResult.mergedPayload
            localSettingsChanged = mergeResult.localSettingsChanged
            localSnippetsChanged = mergeResult.localSnippetsChanged
            deduplicatedSnippetCount += mergeResult.deduplicatedSnippetCount
            if mergeResult.remoteNeedsWrite {
                remoteNeedsWrite = true
            }
        } else {
            // First-time upload: deduplicate local snippets & prune any stale local tombstones before writing
            let cleaned = CloudSyncMerger.deduplicateSnippets(
                localPayload.snippets,
                tombstones: localPayload.deletedSnippetTombstones,
                now: now
            )
            workingPayload.settingsUpdatedAt = CloudSyncMerger.normalizedTimestamp(localPayload.settingsUpdatedAt)
            workingPayload.snippets = cleaned.items
            workingPayload.deletedSnippetTombstones = cleaned.tombstones
            deduplicatedSnippetCount = cleaned.removedDuplicateCount
            localSnippetsChanged = (cleaned.removedDuplicateCount > 0) ||
                (cleaned.items != CloudSyncMerger.normalizeSnippets(localPayload.snippets))
            remoteNeedsWrite = true
        }

        // Also ensure canonical file itself exists if only a conflict copy was found
        let conflictFiles = remotePayloads.map(\.url).filter { $0.standardizedFileURL != canonicalURL.standardizedFileURL }
        if !conflictFiles.isEmpty || !fm.fileExists(atPath: canonicalURL.path) {
            remoteNeedsWrite = true
        }

        // 4. Write updated encrypted vault if needed
        let finalDigest: String
        if remoteNeedsWrite {
            let envelope = try CloudSyncCrypto.encryptPayload(
                workingPayload,
                passphrase: trimmedPass,
                deviceID: deviceID,
                deviceName: deviceName,
                iterations: iterations,
                now: now
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let encoded = try encoder.encode(envelope)
            try coordinatedWrite(encoded, to: canonicalURL)
            finalDigest = sha256Hex(encoded)

            // Clean up conflict copies only AFTER canonical merged vault is safely written
            for conflictURL in conflictFiles {
                try? coordinatedRemove(at: conflictURL)
            }
        } else if let canonicalData = remotePayloads.first(where: { $0.url.standardizedFileURL == canonicalURL.standardizedFileURL })?.rawData {
            finalDigest = sha256Hex(canonicalData)
        } else {
            finalDigest = ""
        }

        return CloudSyncFolderResult(
            mergedPayload: workingPayload,
            localSettingsChanged: localSettingsChanged,
            localSnippetsChanged: localSnippetsChanged,
            wroteRemoteVault: remoteNeedsWrite,
            mergedConflictFileCount: conflictFiles.count,
            deduplicatedSnippetCount: deduplicatedSnippetCount,
            vaultDigest: finalDigest,
            syncedAt: now
        )
    }

    /// Encrypts and writes `payload` directly to the canonical vault in `folderURL` (used when rotating passphrase).
    @discardableResult
    public static func writeEncryptedVault(
        payload: CloudSyncPayload,
        to folderURL: URL,
        passphrase: String,
        deviceID: String,
        deviceName: String,
        iterations: Int = CloudSyncCrypto.defaultIterations,
        now: Date = Date()
    ) throws -> String {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            throw CloudSyncError.syncFolderUnavailable(folderURL.path)
        }
        let envelope = try CloudSyncCrypto.encryptPayload(
            payload,
            passphrase: passphrase,
            deviceID: deviceID,
            deviceName: deviceName,
            iterations: iterations,
            now: now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let raw = try encoder.encode(envelope)
        let targetURL = canonicalVaultURL(in: folderURL)
        try coordinatedWrite(raw, to: targetURL)
        return sha256Hex(raw)
    }

    /// Computes SHA-256 digest of the canonical vault file if present (used by folder watchers to ignore self-writes).
    public static func currentCanonicalVaultDigest(in folderURL: URL) -> String? {
        let url = canonicalVaultURL(in: folderURL)
        guard let data = try? coordinatedRead(at: url) else { return nil }
        return sha256Hex(data)
    }

    /// Returns true if any conflict copy (e.g. `invokecat-sync 2.vault`) or undownloaded iCloud placeholder exists in `folderURL`.
    public static func hasConflictOrPendingVaultFiles(in folderURL: URL) -> Bool {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey],
            options: []
        ) else {
            return false
        }
        let canonical = canonicalVaultURL(in: folderURL).standardizedFileURL
        for url in entries {
            let name = url.lastPathComponent
            if name.hasPrefix(".\(vaultBaseName)"), name.hasSuffix(".\(vaultExtension).icloud") {
                return true
            }
            if isMatchingVaultFilename(name) {
                if url.standardizedFileURL != canonical {
                    return true
                }
                if let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
                   values.isUbiquitousItem == true,
                   values.ubiquitousItemDownloadingStatus == .notDownloaded {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Helpers

    private static func isMatchingVaultFilename(_ filename: String) -> Bool {
        if filename == canonicalVaultFilename { return true }
        // Match conflict copies like "invokecat-sync 2.vault" or "invokecat-sync (MacBook's conflicted copy).vault"
        guard filename.hasPrefix(vaultBaseName), filename.hasSuffix(".\(vaultExtension)") else {
            return false
        }
        return !filename.hasPrefix(".")
    }

    private static func discoverVaultFiles(in folderURL: URL) -> [URL] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let canonical = canonicalVaultURL(in: folderURL).standardizedFileURL
        return entries
            .filter { isMatchingVaultFilename($0.lastPathComponent) }
            .sorted { lhs, rhs in
                // Put canonical file first, then deterministic filename order
                if lhs.standardizedFileURL == canonical { return true }
                if rhs.standardizedFileURL == canonical { return false }
                return lhs.lastPathComponent < rhs.lastPathComponent
            }
    }

    private static func triggerICloudDownloadsIfNeeded(in folderURL: URL) throws -> Bool {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey],
            options: []
        ) else {
            return false
        }

        var triggeredAny = false
        for url in entries {
            let name = url.lastPathComponent

            // Case 1: Placeholder `.invokecat-sync*.vault.icloud`
            if name.hasPrefix(".\(vaultBaseName)"), name.hasSuffix(".\(vaultExtension).icloud") {
                try? fm.startDownloadingUbiquitousItem(at: url)
                triggeredAny = true
                continue
            }

            // Case 2: Ubiquitous dataless item whose status is notDownloaded
            if isMatchingVaultFilename(name),
               let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
               values.isUbiquitousItem == true,
               values.ubiquitousItemDownloadingStatus == .notDownloaded {
                try? fm.startDownloadingUbiquitousItem(at: url)
                triggeredAny = true
            }
        }
        return triggeredAny
    }

    private static func coordinatedRead(at url: URL) throws -> Data {
        var coordinatorError: NSError?
        var readResult: Result<Data, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            readResult = Result { try Data(contentsOf: coordinatedURL) }
        }
        if let readResult {
            switch readResult {
            case .success(let data):
                return data
            case .failure(let error):
                throw CloudSyncError.ioFailed(error.localizedDescription)
            }
        }
        // Fallback if NSFileCoordinator daemon itself was unavailable (e.g., non-iCloud mount or restricted test sandbox)
        do {
            return try Data(contentsOf: url)
        } catch {
            let detail = coordinatorError?.localizedDescription ?? error.localizedDescription
            throw CloudSyncError.ioFailed(detail)
        }
    }

    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinatorError: NSError?
        var writeResult: Result<Void, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            writeResult = Result {
                try data.write(to: coordinatedURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: coordinatedURL.path)
            }
        }
        if let writeResult {
            if case .failure(let error) = writeResult {
                throw CloudSyncError.ioFailed(error.localizedDescription)
            }
            return
        }
        // Fallback if NSFileCoordinator daemon itself was unavailable
        do {
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            let detail = coordinatorError?.localizedDescription ?? error.localizedDescription
            throw CloudSyncError.ioFailed(detail)
        }
    }

    private static func coordinatedRemove(at url: URL) throws {
        var coordinatorError: NSError?
        var didRun = false
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordinatorError) { coordinatedURL in
            didRun = true
            try? FileManager.default.removeItem(at: coordinatedURL)
        }
        if !didRun {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
