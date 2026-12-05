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
        // Spelled-out letters ("P C I E", "D D R") are an acronym the model should join up.
        let tokens = text.split(whereSeparator: { $0.isWhitespace || ".,?!".contains($0) })
        for (a, b) in zip(tokens, tokens.dropFirst()) where isSpelledLetter(a) && isSpelledLetter(b) { return false }
        let range = NSRange(text.startIndex..., in: text)
        return triggers.firstMatch(in: text, options: [], range: range) == nil
    }

    private static func isSpelledLetter(_ token: Substring) -> Bool {
        token.count == 1 && token.first!.isLetter && token != "I" && token.lowercased() != "a"
    }

    // MARK: - Sentence routing

    /// A stretch of a dictation that either goes to the model or is kept as spoken.
    struct Piece: Equatable {
        var text: String
        /// The white space that followed it in the dictation (a space or a paragraph break).
        var separator: String
        var isClean: Bool
    }

    static let maxCleanSentenceWords = 30

    /// A sentence ends at a full stop only when a space or the end follows, so "4.5" stays whole.
    private static let sentence = try! NSRegularExpression(
        pattern: #"[\s\S]+?[.?!]+["')\]]*(?=\s|$)|[\s\S]+$"#)
    /// Cues that the model may want to lay several sentences out together, as a list or a message.
    private static let layoutCue = try! NSRegularExpression(
        pattern: #"\b(bullet|points?|pointers?|first(ly)?|second(ly)?|third(ly)?|steps?|new line|new paragraph|hi|hey|dear|thanks|cheers|regards)\b"#,
        options: [.caseInsensitive])
    private static let fillerLike = try! NSRegularExpression(pattern: #"\blike\b"#, options: [.caseInsensitive])

    /// Splits a longer dictation into stretches that need the model and stretches that do not,
    /// so the model only rewrites the sentences that need work. Returns nil when the whole
    /// text should go to the model in one piece.
    static func pieces(_ raw: String) -> [Piece]? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = text as NSString
        let whole = NSRange(location: 0, length: source.length)
        guard layoutCue.firstMatch(in: text, options: [], range: whole) == nil else { return nil }

        var pieces: [Piece] = []
        let matches = sentence.matches(in: text, options: [], range: whole)
        for (index, match) in matches.enumerated() {
            let body = source.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let end = match.range.location + match.range.length
            let next = index + 1 < matches.count ? matches[index + 1].range.location : source.length
            let gap = source.substring(with: NSRange(location: end, length: max(0, next - end)))
            let leading = source.substring(with: match.range).prefix { $0.isWhitespace }
            let breakBefore = leading.contains("\n")
            let separator = gap.contains("\n") ? "\n\n" : " "
            let clean = isCleanSentence(body)
            if breakBefore, var last = pieces.popLast() {
                last.separator = "\n\n"
                pieces.append(last)
            }
            if var last = pieces.last, last.isClean == clean {
                last.text += last.separator + body
                last.separator = separator
                pieces[pieces.count - 1] = last
            } else {
                pieces.append(Piece(text: body, separator: separator, isClean: clean))
            }
        }
        guard pieces.count > 1, pieces.contains(where: \.isClean) else { return nil }
        return pieces
    }

    /// A sentence that can be pasted as spoken, whatever the length of the dictation it is in.
    static func isCleanSentence(_ sentence: String) -> Bool {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.unicodeScalars.first, let last = text.last else { return false }
        guard CharacterSet.uppercaseLetters.contains(first), ".?!".contains(last) else { return false }
        guard text.split(whereSeparator: { $0.isWhitespace }).count <= maxCleanSentenceWords else { return false }
        guard text.filter({ $0 == "," }).count < 2 else { return false }
        let lower = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        for (a, b) in zip(lower, lower.dropFirst()) where a == b { return false }
        let tokens = text.split(whereSeparator: { $0.isWhitespace || ".,?!".contains($0) })
        for (a, b) in zip(tokens, tokens.dropFirst()) where isSpelledLetter(a) && isSpelledLetter(b) { return false }
        let range = NSRange(text.startIndex..., in: text)
        // "like" is usually a filler in speech, so a sentence with it gets the model.
        guard fillerLike.firstMatch(in: text, options: [], range: range) == nil else { return false }
        return triggers.firstMatch(in: text, options: [], range: range) == nil
    }

    // MARK: - Model routing

    private static let formattingCue = try! NSRegularExpression(
        pattern: "\\b(squared?|cubed?|power|root|plus|minus|times|divided|equals?|sum|integral|derivative|gradient|"
            + "transpose|infinity|latex|alpha|beta|gamma|delta|epsilon|theta|lambda|mu|pi|sigma|phi|omega|"
            + "snake case|camel case|backticks?|function|variable|dot (py|js|ts|md|com|org|io)|"
            + "bullets?|pointers?|firstly|secondly|thirdly|"
            + "(points?|steps?|number) (one|two|three|four|five|[0-9])|([0-9]+|two|three|four|five|six) (points|steps|things)|"
            + "(first|second|third) (point|step|one|thing)|first\\b.{1,200}\\b(second|then|next|after that|finally|lastly)|"
            + "hi|hey|dear|thanks|cheers|regards)\\b",
        options: [.caseInsensitive])

    /// True when the dictation has maths, code, a list or a message in it. List words must
    /// look like a list ("first ... then", "point two", "three steps"): a bare "point" or
    /// "first" is ordinary speech and sent too much prose to the slow model. Those go to the
    /// general model, which follows the formatting rules in the prompt. Plain prose can go
    /// to the small, fast cleanup model.
    static func needsFormattingModel(_ raw: String) -> Bool {
        let range = NSRange(raw.startIndex..., in: raw)
        return formattingCue.firstMatch(in: raw, options: [], range: range) != nil
    }
}
