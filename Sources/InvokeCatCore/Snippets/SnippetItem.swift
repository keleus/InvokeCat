import CryptoKit
import Foundation
import IOKit

public struct SnippetItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var keyword: String
    public var content: String
    public var isSensitive: Bool
    public var isPinned: Bool
    public var useCount: Int
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        keyword: String = "",
        content: String,
        isSensitive: Bool = true,
        isPinned: Bool = false,
        useCount: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.keyword = keyword
        self.content = content
        self.isSensitive = isSensitive
        self.isPinned = isPinned
        self.useCount = useCount
        self.updatedAt = updatedAt
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if isSensitive { return "加密条目" }
        let singleLine = content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        return singleLine.isEmpty ? "未命名常用词" : String(singleLine.prefix(40))
    }

    /// Canonical content used for cross-device and local deduplication.
    /// Normalizes line endings (`\r\n`/`\r` -> `\n`) and trims surrounding whitespace/newlines,
    /// while preserving case sensitivity (important for API keys, tokens, and passwords).
    public var normalizedContent: String {
        Self.normalizedContentForDeduplication(content)
    }

    public static func normalizedContentForDeduplication(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var singleLineContent: String {
        content
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ↵ ")
            .replacingOccurrences(of: "\r", with: "")
    }

    /// Returns a masked summary for sensitive values (e.g. bank cards, API keys) like `sk-•••••••8f2a`.
    public var maskedPreview: String {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSensitive else { return singleLineContent }
        guard trimmed.count > 6 else { return String(repeating: "•", count: max(4, trimmed.count)) }
        let prefix = String(trimmed.prefix(3))
        let suffix = String(trimmed.suffix(4))
        return "\(prefix)••••••••\(suffix)"
    }

    /// Computes strict contiguous + Chinese Pinyin/initials relevance score against `query`,
    /// or nil if it doesn't match. Never performs non-contiguous (gap/subsequence) matching.
    /// Priority: exact/prefix trigger keyword > direct contiguous title & content > Pinyin & initials.
    public func matchScore(for query: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }

        if let wholeScore = singleTokenScore(for: q) {
            return wholeScore
        }

        // Support space-separated multi-keyword AND search (each token must still match contiguously)
        let tokens = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard tokens.count > 1 else { return nil }

        var total = 0
        for token in tokens {
            guard let tokenScore = singleTokenScore(for: token) else {
                return nil
            }
            total += tokenScore
        }
        return max(1, (total / tokens.count) - 100)
    }

    private func singleTokenScore(for q: String) -> Int? {
        let lowerQ = q.lowercased()
        var best: Int?

        func consider(_ score: Int?) {
            guard let s = score else { return }
            if best == nil || s > best! {
                best = s
            }
        }

        // 1. Trigger keyword (strictly contiguous + Pinyin if Chinese)
        let trimmedKw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKw.isEmpty {
            let lowerKw = trimmedKw.lowercased()
            if lowerKw == lowerQ {
                return 1250
            }
            if lowerKw.hasPrefix(lowerQ) {
                consider(1050)
            } else if let direct = FuzzyMatcher.contiguousScore(query: q, candidate: trimmedKw) {
                consider(direct + 60)
            }
            if let py = FuzzyMatcher.pinyinMatchScore(query: q, candidate: trimmedKw) {
                consider(py + 50)
            }
        }

        // 2. Title: direct contiguous match first, then contiguous Pinyin / initials
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            if let direct = FuzzyMatcher.contiguousScore(query: q, candidate: trimmedTitle) {
                consider(direct + 80)
            }
            if let py = FuzzyMatcher.pinyinMatchScore(query: q, candidate: trimmedTitle) {
                consider(py + 20)
            }
        }

        // 3. Non-sensitive Content: direct contiguous match first, then contiguous Pinyin / initials
        if !isSensitive {
            let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedContent.isEmpty {
                if let direct = FuzzyMatcher.contiguousScore(query: q, candidate: trimmedContent) {
                    consider(direct + 50)
                }
                if let py = FuzzyMatcher.pinyinMatchScore(query: q, candidate: trimmedContent) {
                    consider(py - 20)
                }
            }
        }

        return best
    }
}

/// Hardware-bound AES-256-GCM encryption for the local Snippets Vault.
public enum SnippetVaultCrypto {
    private static let infoData = Data("InvokeCat-Snippets-Vault-AES256GCM-v1".utf8)

    public static func hardwareUUID() -> String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return Host.current().localizedName ?? "mac-local" }
        defer { IOObjectRelease(service) }
        if let prop = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
            return prop
        }
        return Host.current().localizedName ?? "mac-local"
    }

    public static func deriveKey(salt: Data, deviceSecret: String? = nil) -> SymmetricKey {
        let secret = deviceSecret ?? "\(hardwareUUID()):\(NSUserName())"
        let inputKey = SymmetricKey(data: Data(secret.utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: infoData,
            outputByteCount: 32
        )
    }

    public static func encrypt(_ plaintext: Data, using key: SymmetricKey) throws -> Data {
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw NSError(domain: "SnippetVaultCrypto", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "AES-GCM 封装失败"
            ])
        }
        return combined
    }

    public static func decrypt(_ ciphertext: Data, using key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        return try AES.GCM.open(box, using: key)
    }

    public static func randomSalt(bytes: Int = 32) -> Data {
        var buffer = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &buffer)
        return Data(buffer)
    }
}

public enum ClipboardToSnippetResult: Equatable, Sendable {
    case added(SnippetItem)
    case updatedExisting(SnippetItem)
    case alreadyExists(SnippetItem)
    case emptyContent
    case unsupportedKind(ClipboardItemKind)
}

private struct SnippetVaultDocument: Codable {
    var items: [SnippetItem]
    var deletedTombstones: [UUID: Date]
}

public final class SnippetStore: ObservableObject {
    public static let shared = SnippetStore()

    @Published public private(set) var items: [SnippetItem] = []
    public private(set) var deletedTombstones: [UUID: Date] = [:]
    public var onLocalSnippetsChanged: (() -> Void)?

    private let vaultURL: URL
    private let saltURL: URL
    private let deviceSecretOverride: String?

    public init(vaultURL: URL? = nil, saltURL: URL? = nil, deviceSecretOverride: String? = nil) {
        let base = AppSettingsStore.appSupportDirectory
        self.vaultURL = vaultURL ?? base.appendingPathComponent("snippets.vault")
        self.saltURL = saltURL ?? base.appendingPathComponent("vault.salt")
        self.deviceSecretOverride = deviceSecretOverride
        load()
    }

    public func search(query: String) -> [SnippetItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return sortedItems()
        }

        var scored: [(SnippetItem, Int)] = []
        for item in items {
            if let score = item.matchScore(for: trimmed) {
                let usageBoost = min(80, item.useCount * 8) + (item.isPinned ? 40 : 0)
                scored.append((item, score + usageBoost))
            }
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.updatedAt > rhs.0.updatedAt
            }
            .map { $0.0 }
    }

    @discardableResult
    public func add(
        title: String,
        keyword: String = "",
        content: String,
        isSensitive: Bool = true,
        isPinned: Bool = false
    ) -> SnippetItem {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedContent = SnippetItem.normalizedContentForDeduplication(content)
        let now = CloudSyncMerger.normalizedTimestamp(Date())

        if !normalizedContent.isEmpty,
           let idx = items.firstIndex(where: { $0.normalizedContent == normalizedContent }) {
            var existing = items[idx]
            if !trimmedTitle.isEmpty {
                existing.title = trimmedTitle
            }
            if !trimmedKeyword.isEmpty {
                existing.keyword = trimmedKeyword
            }
            existing.content = content
            existing.isSensitive = isSensitive
            existing.isPinned = existing.isPinned || isPinned
            existing.updatedAt = max(now, CloudSyncMerger.normalizedTimestamp(existing.updatedAt))
            deletedTombstones.removeValue(forKey: existing.id)
            items[idx] = existing
            items = sortedItems()
            save()
            onLocalSnippetsChanged?()
            return existing
        }

        let item = SnippetItem(
            title: trimmedTitle,
            keyword: trimmedKeyword,
            content: content,
            isSensitive: isSensitive,
            isPinned: isPinned,
            useCount: 0,
            updatedAt: now
        )
        deletedTombstones.removeValue(forKey: item.id)
        items.insert(item, at: 0)
        items = sortedItems()
        save()
        onLocalSnippetsChanged?()
        return item
    }

    /// Finds an existing snippet whose normalized content matches a text clipboard item.
    public func existingSnippet(matchingClipboardItem item: ClipboardItem) -> SnippetItem? {
        guard item.kind == .text, let text = item.text else { return nil }
        let normalized = SnippetItem.normalizedContentForDeduplication(text)
        guard !normalized.isEmpty else { return nil }
        return items.first(where: { $0.normalizedContent == normalized })
    }

    /// Quickly adds a plain-text clipboard item as a snippet/memo without overwriting
    /// existing duplicates (preserving any existing title, keyword, masking, and pin state).
    @discardableResult
    public func addFromClipboard(
        _ item: ClipboardItem,
        isSensitive: Bool = false
    ) -> ClipboardToSnippetResult {
        guard item.kind == .text else {
            return .unsupportedKind(item.kind)
        }
        let rawText = item.text ?? ""
        let normalized = SnippetItem.normalizedContentForDeduplication(rawText)
        guard !normalized.isEmpty else {
            return .emptyContent
        }
        if let existing = items.first(where: { $0.normalizedContent == normalized }) {
            return .alreadyExists(existing)
        }

        let created = add(
            title: "",
            keyword: "",
            content: rawText,
            isSensitive: isSensitive,
            isPinned: false
        )
        return .added(created)
    }

    /// Saves a plain-text clipboard item as a masked (sensitive) snippet with optional title & keyword.
    /// If an entry with the same normalized content already exists, upgrades it to sensitive and updates
    /// its title/keyword (returning `.alreadyExists` when no fields actually changed).
    @discardableResult
    public func saveClipboardAsSecret(
        _ item: ClipboardItem,
        title: String = "",
        keyword: String = ""
    ) -> ClipboardToSnippetResult {
        guard item.kind == .text else {
            return .unsupportedKind(item.kind)
        }
        let rawText = item.text ?? ""
        let normalized = SnippetItem.normalizedContentForDeduplication(rawText)
        guard !normalized.isEmpty else {
            return .emptyContent
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)

        if let idx = items.firstIndex(where: { $0.normalizedContent == normalized }) {
            var existing = items[idx]
            if existing.isSensitive && existing.title == trimmedTitle && existing.keyword == trimmedKeyword {
                return .alreadyExists(existing)
            }
            existing.title = trimmedTitle
            existing.keyword = trimmedKeyword
            existing.isSensitive = true
            existing.updatedAt = max(
                CloudSyncMerger.normalizedTimestamp(Date()),
                CloudSyncMerger.normalizedTimestamp(existing.updatedAt)
            )
            deletedTombstones.removeValue(forKey: existing.id)
            items[idx] = existing
            items = sortedItems()
            save()
            onLocalSnippetsChanged?()
            return .updatedExisting(existing)
        }

        let created = add(
            title: trimmedTitle,
            keyword: trimmedKeyword,
            content: rawText,
            isSensitive: true,
            isPinned: false
        )
        return .added(created)
    }

    public func update(_ updated: SnippetItem) {
        guard let idx = items.firstIndex(where: { $0.id == updated.id }) else { return }
        var copy = updated
        copy.title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.keyword = copy.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.updatedAt = max(CloudSyncMerger.normalizedTimestamp(Date()), CloudSyncMerger.normalizedTimestamp(items[idx].updatedAt))
        deletedTombstones.removeValue(forKey: copy.id)
        items[idx] = copy
        items = sortedItems()
        save()
        onLocalSnippetsChanged?()
    }

    public func togglePin(_ item: SnippetItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPinned.toggle()
        items[idx].updatedAt = max(CloudSyncMerger.normalizedTimestamp(Date()), CloudSyncMerger.normalizedTimestamp(items[idx].updatedAt))
        items = sortedItems()
        save()
        onLocalSnippetsChanged?()
    }

    public func toggleSensitive(_ item: SnippetItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isSensitive.toggle()
        items[idx].updatedAt = max(CloudSyncMerger.normalizedTimestamp(Date()), CloudSyncMerger.normalizedTimestamp(items[idx].updatedAt))
        save()
        onLocalSnippetsChanged?()
    }

    public func recordUsage(_ item: SnippetItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].useCount += 1
        items[idx].updatedAt = max(CloudSyncMerger.normalizedTimestamp(Date()), CloudSyncMerger.normalizedTimestamp(items[idx].updatedAt))
        items = sortedItems()
        save()
        onLocalSnippetsChanged?()
    }

    public func delete(_ item: SnippetItem) {
        let existingUpdatedAt = items.first(where: { $0.id == item.id })?.updatedAt ?? item.updatedAt
        items.removeAll { $0.id == item.id }
        let deletionDate = CloudSyncMerger.normalizedTimestamp(max(Date(), existingUpdatedAt))
        deletedTombstones[item.id] = deletionDate
        deletedTombstones = CloudSyncMerger.pruneTombstones(deletedTombstones)
        save()
        onLocalSnippetsChanged?()
    }

    /// Applies remotely merged snippets and tombstones without triggering a redundant sync push.
    public func applyRemoteMerge(items mergedItems: [SnippetItem], deletedTombstones mergedTombstones: [UUID: Date]) {
        self.items = Self.canonicalSorted(mergedItems)
        self.deletedTombstones = CloudSyncMerger.pruneTombstones(mergedTombstones)
        save()
    }

    private func sortedItems() -> [SnippetItem] {
        Self.canonicalSorted(items)
    }

    private static func canonicalSorted(_ list: [SnippetItem]) -> [SnippetItem] {
        list.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.useCount != rhs.useCount { return lhs.useCount > rhs.useCount }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private func loadOrCreateKey() -> SymmetricKey {
        let fm = FileManager.default
        let salt: Data
        if fm.fileExists(atPath: saltURL.path), let existing = try? Data(contentsOf: saltURL), existing.count >= 16 {
            salt = existing
        } else {
            salt = SnippetVaultCrypto.randomSalt(bytes: 32)
            let dir = saltURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? salt.write(to: saltURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: saltURL.path)
        }
        return SnippetVaultCrypto.deriveKey(salt: salt, deviceSecret: deviceSecretOverride)
    }

    public func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: vaultURL.path),
              let encrypted = try? Data(contentsOf: vaultURL) else {
            return
        }
        let key = loadOrCreateKey()
        guard let plaintext = try? SnippetVaultCrypto.decrypt(encrypted, using: key) else {
            NSLog("[InvokeCat] Failed to decrypt snippets vault")
            return
        }
        let decoder = JSONDecoder()
        if let doc = try? decoder.decode(SnippetVaultDocument.self, from: plaintext) {
            let deduped = CloudSyncMerger.deduplicateSnippets(
                doc.items,
                tombstones: doc.deletedTombstones
            )
            items = Self.canonicalSorted(deduped.items)
            deletedTombstones = deduped.tombstones
            if deduped.removedDuplicateCount > 0 {
                save()
            }
        } else if let legacyItems = try? decoder.decode([SnippetItem].self, from: plaintext) {
            let deduped = CloudSyncMerger.deduplicateSnippets(legacyItems, tombstones: [:])
            items = Self.canonicalSorted(deduped.items)
            deletedTombstones = deduped.tombstones
            if deduped.removedDuplicateCount > 0 {
                save()
            }
        } else {
            NSLog("[InvokeCat] Failed to decode snippets vault")
        }
    }

    public func save() {
        do {
            let encoder = JSONEncoder()
            let doc = SnippetVaultDocument(
                items: items,
                deletedTombstones: CloudSyncMerger.pruneTombstones(deletedTombstones)
            )
            let plaintext = try encoder.encode(doc)
            let key = loadOrCreateKey()
            let encrypted = try SnippetVaultCrypto.encrypt(plaintext, using: key)

            let dir = vaultURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try encrypted.write(to: vaultURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: vaultURL.path)
        } catch {
            NSLog("[InvokeCat] Failed to save encrypted snippets vault: \(error)")
        }
    }
}
