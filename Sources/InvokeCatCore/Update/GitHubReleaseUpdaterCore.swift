import CryptoKit
import Foundation

public struct SemanticVersion: Comparable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public init(major: Int, minor: Int, patch: Int = 0, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    /// Parses version strings such as "1.0.0", "v1.2.3", "V2.1", "v1.2.3-beta.1+build.4".
    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // Strip build metadata (+...)
        if let plusIndex = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIndex])
        }

        // Split prerelease (-...)
        let corePart: String
        let preParts: [String]
        if let dashIndex = trimmed.firstIndex(of: "-") {
            corePart = String(trimmed[..<dashIndex])
            let preRaw = String(trimmed[trimmed.index(after: dashIndex)...])
            preParts = preRaw.split(separator: ".").map(String.init)
        } else {
            corePart = trimmed
            preParts = []
        }

        let numbers = corePart.split(separator: ".").map(String.init)
        guard !numbers.isEmpty, numbers.count <= 3 else { return nil }
        let parsed = numbers.compactMap { Int($0) }
        guard parsed.count == numbers.count, parsed.allSatisfy({ $0 >= 0 }) else { return nil }

        self.major = parsed[0]
        self.minor = parsed.count > 1 ? parsed[1] : 0
        self.patch = parsed.count > 2 ? parsed[2] : 0
        self.prerelease = preParts
    }

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty { return base }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // Stable release > prerelease of same version
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = max(lhs.prerelease.count, rhs.prerelease.count)
        for idx in 0..<count {
            if idx >= lhs.prerelease.count { return true }
            if idx >= rhs.prerelease.count { return false }
            let a = lhs.prerelease[idx]
            let b = rhs.prerelease[idx]
            if a == b { continue }
            if let ai = Int(a), let bi = Int(b) {
                return ai < bi
            }
            if Int(a) != nil { return true }
            if Int(b) != nil { return false }
            return a < b
        }
        return false
    }
}

public struct GitHubReleaseAsset: Codable, Equatable, Hashable, Sendable {
    public let name: String
    public let browserDownloadURL: URL
    public let size: Int64
    public let contentType: String?

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
        case contentType = "content_type"
    }

    public init(name: String, browserDownloadURL: URL, size: Int64, contentType: String? = nil) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
        self.contentType = contentType
    }

    public var isDMG: Bool {
        name.lowercased().hasSuffix(".dmg")
    }

    public var isZIP: Bool {
        name.lowercased().hasSuffix(".zip")
    }

    public var isInstallableArchive: Bool {
        isDMG || isZIP
    }
}

public struct GitHubReleaseInfo: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let draft: Bool
    public let prerelease: Bool
    public let publishedAt: String?
    public let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    public init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        htmlURL: URL,
        draft: Bool = false,
        prerelease: Bool = false,
        publishedAt: String? = nil,
        assets: [GitHubReleaseAsset] = []
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }

    public var semanticVersion: SemanticVersion? {
        SemanticVersion(parsing: tagName)
    }

    public var displayVersion: String {
        tagName.hasPrefix("v") || tagName.hasPrefix("V") ? tagName : "v\(tagName)"
    }

    /// Selects the best macOS installation asset (preferring .dmg, universal or matching architecture, then .zip).
    public func preferredInstallAsset(architecture: String = GitHubReleaseUpdaterCore.currentArchitecture) -> GitHubReleaseAsset? {
        let installables = assets.filter { $0.isInstallableArchive }
        guard !installables.isEmpty else { return nil }

        let arch = architecture.lowercased()
        let otherArch = arch == "arm64" ? "x86_64" : "arm64"

        func score(_ asset: GitHubReleaseAsset) -> Int {
            let lower = asset.name.lowercased()
            var points = 0
            // Prefer .dmg over .zip (primary release format)
            if asset.isDMG { points += 100 }
            else if asset.isZIP { points += 50 }

            // Prefer matching arch or universal binary
            if lower.contains("universal") {
                points += 40
            } else if lower.contains(arch) {
                points += 35
            } else if lower.contains(otherArch) || lower.contains("intel") && arch == "arm64" {
                points -= 80
            } else {
                // Architecture-agnostic naming (e.g. InvokeCat-v1.0.0.dmg)
                points += 20
            }

            if lower.contains("invokecat") {
                points += 10
            }
            return points
        }

        return installables.max(by: { score($0) < score($1) })
    }

    /// Finds an accompanying SHA-256 checksum asset for the given install asset if published.
    public func checksumAsset(for installAsset: GitHubReleaseAsset) -> GitHubReleaseAsset? {
        let exactName = "\(installAsset.name).sha256".lowercased()
        if let exact = assets.first(where: { $0.name.lowercased() == exactName }) {
            return exact
        }
        return assets.first(where: {
            let lower = $0.name.lowercased()
            return lower == "sha256sums.txt" || lower == "sha256sums" || lower == "checksums.txt"
        })
    }
}

public enum UpdateAvailability: Equatable, Sendable {
    case upToDate
    case updateAvailable(release: GitHubReleaseInfo, asset: GitHubReleaseAsset?)
}

public enum GitHubReleaseUpdaterCore {
    public static let defaultOwner = "keleus"
    public static let defaultRepo = "InvokeCat"

    public static var currentArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static func latestReleaseAPIURL(owner: String = defaultOwner, repo: String = defaultRepo) -> URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    public static func releasesListAPIURL(owner: String = defaultOwner, repo: String = defaultRepo) -> URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=10")!
    }

    public static func releasesWebURL(owner: String = defaultOwner, repo: String = defaultRepo) -> URL {
        URL(string: "https://github.com/\(owner)/\(repo)/releases")!
    }

    public static func evaluate(
        currentVersion: String,
        latestRelease: GitHubReleaseInfo,
        architecture: String = currentArchitecture
    ) -> UpdateAvailability {
        guard !latestRelease.draft,
              let current = SemanticVersion(parsing: currentVersion),
              let remote = latestRelease.semanticVersion else {
            return .upToDate
        }
        if remote > current {
            let asset = latestRelease.preferredInstallAsset(architecture: architecture)
            return .updateAvailable(release: latestRelease, asset: asset)
        }
        return .upToDate
    }

    /// Selects the highest non-draft (and non-prerelease unless none exist) release from a list.
    public static func selectLatestStableRelease(from releases: [GitHubReleaseInfo]) -> GitHubReleaseInfo? {
        let nonDraft = releases.filter { !$0.draft }
        let stable = nonDraft.filter { !$0.prerelease }
        let candidates = stable.isEmpty ? nonDraft : stable
        return candidates.max { lhs, rhs in
            switch (lhs.semanticVersion, rhs.semanticVersion) {
            case let (l?, r?): return l < r
            case (nil, _?): return true
            case (_?, nil): return false
            case (nil, nil): return (lhs.publishedAt ?? "") < (rhs.publishedAt ?? "")
            }
        }
    }

    /// Parses a standard `shasum -a 256` output line or bare 64-char hex digest.
    public static func parseSHA256(from text: String, matchingFileName fileName: String) -> String? {
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for line in lines {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let first = parts.first else { continue }
            let hash = String(first).lowercased()
            guard isValidSHA256Hex(hash) else { continue }

            if parts.count == 1 {
                return hash
            }

            let rawPath = String(parts.dropFirst().joined(separator: " "))
                .trimmingCharacters(in: CharacterSet(charactersIn: "* "))
            let baseName = URL(fileURLWithPath: rawPath).lastPathComponent
            if baseName.caseInsensitiveCompare(fileName) == .orderedSame {
                return hash
            }
        }
        return nil
    }

    public static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func isValidSHA256Hex(_ s: String) -> Bool {
        guard s.count == 64 else { return false }
        return s.unicodeScalars.allSatisfy { scalar in
            (scalar >= "0" && scalar <= "9") || (scalar >= "a" && scalar <= "f")
        }
    }
}
