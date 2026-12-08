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
    public var ocrText: String?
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
        ocrText: String? = nil,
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
        self.ocrText = ocrText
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
            let singleLine = (text ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ↵ ")
                .replacingOccurrences(of: "\r", with: "")
            return singleLine.isEmpty ? "(空白文本)" : String(singleLine.prefix(120))
        case .image:
            if let ocr = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                let single = ocr.replacingOccurrences(of: "\n", with: " ")
                return String(single.prefix(80))
            }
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
            return "image 图片 \(ocrText ?? "") \(sourceAppName ?? "")"
        case .file:
            return (filePaths ?? []).joined(separator: " ")
        }
    }
}
