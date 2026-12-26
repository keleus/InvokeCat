import Foundation

public enum ClipboardItemKind: String, Codable, Sendable {
    case text
    case image
    case file
}

public struct ClipboardItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: ClipboardItemKind
    public let text: String?
    public let imageFilename: String?
    public let imageWidth: Int?
    public let imageHeight: Int?
    public let filePaths: [String]?
    public let sourceAppName: String?
    public let sourceAppBundleID: String?
    public var createdAt: Date
    public var isPinned: Bool
    public let contentHash: String

    public init(
        id: UUID = UUID(),
        kind: ClipboardItemKind,
        text: String? = nil,
        imageFilename: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        filePaths: [String]? = nil,
        sourceAppName: String? = nil,
        sourceAppBundleID: String? = nil,
        createdAt: Date = Date(),
        isPinned: Bool = false,
        contentHash: String
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFilename = imageFilename
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.filePaths = filePaths
        self.sourceAppName = sourceAppName
        self.sourceAppBundleID = sourceAppBundleID
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.contentHash = contentHash
    }

    public var previewTitle: String {
        switch kind {
        case .text:
            let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = trimmed.lazy.filter { $0 != "\r" }.prefix(120)
            let singleLine = String(prefix)
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\n", with: " ↵ ")
            return singleLine.isEmpty ? "(空白文本)" : String(singleLine.prefix(120))
        case .image:
            if let w = imageWidth, let h = imageHeight {
                return "图片 (\(w) × \(h))"
            }
            return "图片"
        case .file:
            let paths = filePaths ?? []
            if paths.count == 1, let first = paths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            return "\(paths.count) 个文件"
        }
    }

    public var searchableText: String {
        switch kind {
        case .text:
            return text ?? ""
        case .image:
            return ""
        case .file:
            return (filePaths ?? []).joined(separator: "\n")
        }
    }
}

public struct ClipboardRetentionResult: Equatable, Sendable {
    public let kept: [ClipboardItem]
    public let evicted: [ClipboardItem]

    public init(kept: [ClipboardItem], evicted: [ClipboardItem]) {
        self.kept = kept
        self.evicted = evicted
    }
}

public enum ClipboardRetentionPolicy {
    /// Applies time-based expiration and optional count limit (`<= 0` = unlimited) to clipboard items.
    /// Pinned items are always preserved regardless of age or count limit.
    public static func prune(
        items: [ClipboardItem],
        maxItems: Int,
        retentionPeriod: ClipboardRetentionPeriod,
        now: Date = Date()
    ) -> ClipboardRetentionResult {
        let pinned = items
            .filter { $0.isPinned }
            .sorted { $0.createdAt > $1.createdAt }
        var unpinned = items
            .filter { !$0.isPinned }
            .sorted { $0.createdAt > $1.createdAt }
        var evicted: [ClipboardItem] = []

        if let maxAge = retentionPeriod.timeInterval {
            let cutoff = now.addingTimeInterval(-maxAge)
            var withinWindow: [ClipboardItem] = []
            withinWindow.reserveCapacity(unpinned.count)
            for item in unpinned {
                if item.createdAt >= cutoff {
                    withinWindow.append(item)
                } else {
                    evicted.append(item)
                }
            }
            unpinned = withinWindow
        }

        if maxItems > 0 {
            let effectiveMax = max(20, maxItems)
            let allowedUnpinned = max(0, effectiveMax - pinned.count)
            if unpinned.count > allowedUnpinned {
                evicted.append(contentsOf: unpinned[allowedUnpinned...])
                unpinned = Array(unpinned.prefix(allowedUnpinned))
            }
        }

        return ClipboardRetentionResult(kept: pinned + unpinned, evicted: evicted)
    }
}
