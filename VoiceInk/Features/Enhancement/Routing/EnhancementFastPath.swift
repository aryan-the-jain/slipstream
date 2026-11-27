import Foundation

/// Decides when a dictation needs no cleanup model at all.
enum EnhancementFastPath {
    static let maxWords = 14

    private static let triggers: NSRegularExpression = {
        let words = [
            "um+", "uh+", "erm+", "you know", "i mean", "no wait", "actually", "sorry", "scratch that", "sort of",
            "new line", "new paragraph", "full stop", "comma", "colon", "question mark", "bracket", "bullet",
            "points?", "pointers?", "first(ly)?", "second(ly)?", "third(ly)?", "then", "steps?",
            "squared?", "cubed?", "power", "root", "plus", "minus", "times", "divided", "equals?", "over",
            "sum", "integral", "derivative", "gradient", "transpose", "infinity", "latex",
            "alpha", "beta", "gamma", "delta", "epsilon", "theta", "lambda", "mu", "pi", "sigma", "phi", "omega",
            "snake case", "camel case", "backticks?", "function", "variable", "dot (py|js|ts|md|com|org|io)",
            "percent", "hi", "hey", "dear", "thanks", "cheers", "regards",
        ]
        let pattern = "\\b(" + words.joined(separator: "|") + ")\\b"
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func canSkipModel(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.unicodeScalars.first, let last = text.last else { return false }
        let wordCount = text.split(whereSeparator: { $0.isWhitespace }).count
        guard wordCount <= maxWords else { return false }
        // Needs capital + end punctuation already (the speech model usually provides both).
        guard CharacterSet.uppercaseLetters.contains(first), ".?!".contains(last) else { return false }
        // Two or more commas can be a spoken list.
        guard text.filter({ $0 == "," }).count < 2 else { return false }
        // Repeated words ("so so", "the the") need cleanup.
        let lower = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        for (a, b) in zip(lower, lower.dropFirst()) where a == b { return false }
        let range = NSRange(text.startIndex..., in: text)
        return triggers.firstMatch(in: text, options: [], range: range) == nil
    }
}
