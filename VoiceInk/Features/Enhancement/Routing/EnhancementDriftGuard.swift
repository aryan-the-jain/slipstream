import Foundation

/// Detects when the cleanup model rewrote, answered or truncated the dictation.
enum EnhancementDriftGuard {
    private static let fillers: Set<String> = [
        "um", "uh", "like", "you", "know", "sort", "okay", "yeah", "actually", "wait",
        "mean", "sorry", "just", "basically", "so", "the", "and",
    ]

    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter || !$0.isASCII })
            .map(String.init)
            .filter { $0.count >= 3 }
    }

    /// Returns a reason string when `cleaned` should be rejected in favour of `raw`.
    static func driftReason(raw: String, cleaned: String) -> String? {
        let rawWords = words(raw)
        let cleanedWords = words(cleaned)
        guard !cleanedWords.isEmpty else { return nil }

        // Prefix match tolerates small edits: square → squared, watch → watching, drain → train fails (ok, one word).
        let rawPrefixes = Set(rawWords.map { String($0.prefix(4)) })
        let novelCount = cleanedWords.filter { !rawPrefixes.contains(String($0.prefix(4))) }.count
        let novelRatio = Double(novelCount) / Double(cleanedWords.count)

        let rawContent = rawWords.filter { !fillers.contains($0) }.count
        let cleanedContent = cleanedWords.filter { !fillers.contains($0) }.count
        let keptRatio = Double(cleanedContent) / Double(max(rawContent, 1))

        if novelCount >= 4 && novelRatio >= 0.4 { return "novel=\(novelCount)/\(cleanedWords.count)" }
        if keptRatio > 2.0 && cleanedContent >= 8 { return "grew=\(keptRatio)" }
        if keptRatio < 0.55 && rawContent >= 15 { return "dropped=\(keptRatio)" }
        return nil
    }
}
