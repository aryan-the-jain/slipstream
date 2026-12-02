import Foundation

/// Catches a cleanup that changed a number.
///
/// A small model occasionally rewrites a figure it was only asked to tidy: "over 30 seconds"
/// came back as "over 3.5 minutes". The drift guard can't see a one-word change, so this
/// checks every number in the cleaned text against the transcript. A number passes if the
/// speaker said it, as digits or as words ("twenty five" = 25, "three point five" = 3.5).
/// A sentence with a number that fails is replaced by the sentence as it was spoken.
enum EnhancementNumberGuard {
    enum Outcome: Equatable {
        case unchanged
        case repaired(text: String, sentences: Int)
        /// A number was changed and the sentence it came from could not be found.
        case unrepairable
    }

    /// - Parameter knownTerms: vocabulary and on-screen terms. A digit that is part of one
    ///   ("C2C", "DDR5") is a spelling, not a figure the model changed.
    static func check(raw: String, cleaned: String, knownTerms: [String] = []) -> Outcome {
        let allowed = allowedNumbers(in: raw)
        // List numbering ("1. ") is blanked out, keeping every position the same, so it is
        // neither read as a number nor split off as a sentence of its own.
        var masked = cleaned
        for match in listMarker.matches(in: cleaned, range: NSRange(location: 0, length: (cleaned as NSString).length)).reversed() {
            masked = (masked as NSString).replacingCharacters(
                in: match.range, with: String(repeating: " ", count: match.range.length))
        }
        for term in knownTerms where term.contains(where: \.isNumber) {
            var search = NSRange(location: 0, length: (masked as NSString).length)
            while true {
                let found = (masked as NSString).range(of: term, options: [.caseInsensitive], range: search)
                guard found.location != NSNotFound else { break }
                masked = (masked as NSString).replacingCharacters(
                    in: found, with: String(repeating: " ", count: found.length))
                let next = found.location + found.length
                search = NSRange(location: next, length: (masked as NSString).length - next)
            }
        }
        let source = masked as NSString
        let rawSentences = sentenceRanges(in: raw).map { (raw as NSString).substring(with: $0) }

        var result = cleaned
        var repaired = 0
        // Back to front, so earlier ranges stay valid while text is replaced.
        for range in sentenceRanges(in: masked).reversed() {
            let sentence = source.substring(with: range)
            guard !numbers(in: sentence).allSatisfy(allowed.contains) else { continue }
            guard let original = bestMatch(for: sentence, among: rawSentences) else { return .unrepairable }
            // Keep the spacing in front of the sentence, and start it with a capital.
            let lead = String(sentence.prefix { $0.isWhitespace })
            let restored = original.prefix(1).uppercased() + original.dropFirst()
            result = (result as NSString).replacingCharacters(in: range, with: lead + restored)
            repaired += 1
        }
        return repaired == 0 ? .unchanged : .repaired(text: result, sentences: repaired)
    }

    // MARK: Numbers in text

    private static let digitRun = try! NSRegularExpression(pattern: "[0-9]+")
    private static let thousandsSeparator = try! NSRegularExpression(pattern: "(?<=[0-9]),(?=[0-9]{3}(?![0-9]))")
    private static let listMarker = try! NSRegularExpression(pattern: #"^\s*[0-9]+[.)]\s"#, options: [.anchorsMatchLines])
    private static let sentence = try! NSRegularExpression(pattern: #"[^\n.?!]+(?:[.?!]+(?=\s|$)|(?=\n)|$)|[^\n]+"#)

    /// Runs of digits, ignoring list numbering ("1. ") and thousands separators ("1,000").
    static func numbers(in text: String) -> [String] {
        var cleaned = text
        for regex in [listMarker, thousandsSeparator] {
            cleaned = regex.stringByReplacingMatches(
                in: cleaned, range: NSRange(location: 0, length: (cleaned as NSString).length), withTemplate: "")
        }
        let source = cleaned as NSString
        return digitRun.matches(in: cleaned, range: NSRange(location: 0, length: source.length))
            .map { normalised(source.substring(with: $0.range)) }
    }

    private static func normalised(_ digits: String) -> String {
        let trimmed = digits.drop { $0 == "0" }
        return trimmed.isEmpty ? "0" : String(trimmed)
    }

    private static let units: [String: Int] = [
        "zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
        "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20,
        "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7,
        "eighth": 8, "ninth": 9, "tenth": 10, "once": 1, "twice": 2, "couple": 2, "pair": 2, "dozen": 12,
    ]
    private static let scales: [String: Int] = ["hundred": 100, "thousand": 1_000, "million": 1_000_000]
    /// Words that stand for a fraction can come out as several different digits (0.5, 1/2, 50%).
    private static let fractions: [String: [String]] = [
        "half": ["0", "5", "1", "2", "50"], "quarter": ["0", "25", "1", "4"], "double": ["2"], "triple": ["3"],
    ]

    /// Every number the transcript could reasonably be written with.
    static func allowedNumbers(in raw: String) -> Set<String> {
        var allowed = Set(numbers(in: raw))
        let words = raw.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)

        var run: [String] = []
        func closeRun() {
            // Any stretch of the run may be what the cleanup wrote as one figure, and two
            // stretches side by side may be read together ("twenty twenty six" = 2026).
            for start in run.indices {
                for end in start..<run.count {
                    let value = String(value(of: Array(run[start...end])))
                    allowed.insert(value)
                    for next in (end + 1)..<max(end + 1, run.count) {
                        allowed.insert(value + String(Self.value(of: Array(run[(end + 1)...next]))))
                    }
                }
            }
            run = []
        }
        for word in words {
            if units[word] != nil || scales[word] != nil {
                run.append(word)
            } else if let digits = fractions[word] {
                allowed.formUnion(digits)
            } else if word == "and" || word == "a", !run.isEmpty {
                continue  // "a hundred and five"
            } else {
                closeRun()
            }
        }
        closeRun()
        return allowed
    }

    /// "two hundred and five" = 205, "three thousand" = 3000.
    private static func value(of words: [String]) -> Int {
        var total = 0
        var current = 0
        for word in words {
            if let unit = units[word] {
                current += unit
            } else if let scale = scales[word] {
                current = max(current, 1) * scale
                if scale >= 1_000 {
                    total += current
                    current = 0
                }
            }
        }
        return total + current
    }

    // MARK: Sentences

    private static func sentenceRanges(in text: String) -> [NSRange] {
        sentence.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
            .map(\.range)
            .filter { $0.length > 0 }
    }

    /// The spoken sentence that shares the most words with a cleaned one.
    private static func bestMatch(for cleanedSentence: String, among rawSentences: [String]) -> String? {
        func wordSet(_ text: String) -> Set<String> {
            Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 3 })
        }
        let target = wordSet(cleanedSentence)
        guard !target.isEmpty else { return nil }
        var best: (sentence: String, score: Double)?
        for candidate in rawSentences {
            let words = wordSet(candidate)
            guard !words.isEmpty else { continue }
            let score = Double(target.intersection(words).count) / Double(target.union(words).count)
            if score > (best?.score ?? 0) { best = (candidate, score) }
        }
        guard let best, best.score >= 0.5 else { return nil }
        return best.sentence.trimmingCharacters(in: .whitespaces)
    }
}
