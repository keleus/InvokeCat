import Foundation

/// Keeps installed apps ahead of launcher-internal tools, settings pages and memos
/// unless the built-in is clearly the more specific match.
public enum LauncherRankingPolicy {
    public static let builtInFeaturePenalty = 260
    public static let settingsPenalty = 360
    public static let snippetPenalty = 320
    public static let builtInUsageBoostCap = 40
    public static let snippetMaxResults = 4

    public static func adjustedBuiltInScore(rawScore: Int, usageBoost: Int) -> Int {
        max(1, rawScore - builtInFeaturePenalty + min(builtInUsageBoostCap, max(0, usageBoost)))
    }

    public static func adjustedSettingsScore(rawScore: Int, usageBoost: Int) -> Int {
        max(1, rawScore - settingsPenalty + min(builtInUsageBoostCap, max(0, usageBoost)))
    }

    public static func adjustedSnippetScore(rawScore: Int) -> Int {
        max(1, rawScore - snippetPenalty)
    }
}
