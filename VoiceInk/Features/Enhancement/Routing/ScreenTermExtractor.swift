import Foundation

/// Picks the technical terms out of the text recognised on screen, so the cleanup step
/// can spell them the way the page does ("so cam" is SOCAMM when SOCAMM is on screen).
///
/// Only a short list of terms leaves this function. The screen text itself is never
/// given to the model: a small model repeats long context back into its answer.
enum ScreenTermExtractor {
    static let defaultLimit = 40

    private enum Shape: Int {
        case name = 0  // Capitalised word that is not an ordinary word: Vera, Olympus
        case acronym = 1  // CXL, IPC, TEE-IO
        case mixed = 2  // NVLink, PCIe, DDR5, C2C
    }

    /// - Parameter isCommonWord: true for an ordinary lowercase dictionary word.
    static func terms(in text: String, isCommonWord: (String) -> Bool, limit: Int = defaultLimit) -> [String] {
        var counts: [String: Int] = [:]
        var shapes: [String: Shape] = [:]
        var order: [String] = []
        var sentenceStarts: [String: Int] = [:]

        for line in text.split(whereSeparator: \.isNewline) {
            var startsSentence = true
            for rawToken in line.split(whereSeparator: \.isWhitespace) {
                let token = trimmed(String(rawToken))
                defer { startsSentence = rawToken.last.map { ".?!:".contains($0) } ?? false }
                guard let shape = shape(of: token, startsSentence: startsSentence, isCommonWord: isCommonWord)
                else {
                    // A name at the start of a sentence still counts, if it is seen elsewhere too.
                    if startsSentence, self.shape(of: token, startsSentence: false, isCommonWord: isCommonWord) == .name {
                        sentenceStarts[token, default: 0] += 1
                    }
                    continue
                }
                if counts[token] == nil { order.append(token) }
                counts[token, default: 0] += 1
                shapes[token] = shape
            }
        }

        for (token, count) in sentenceStarts where counts[token] != nil { counts[token, default: 0] += count }

        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let kept = order.filter { token in
            // A capitalised word seen once is as likely a heading or a button as a name.
            shapes[token] != .name || (counts[token] ?? 0) >= 2
        }
        let ranked = kept.sorted { a, b in
            let scoreA = min(counts[a] ?? 0, 5) + (shapes[a]?.rawValue ?? 0) * 2
            let scoreB = min(counts[b] ?? 0, 5) + (shapes[b]?.rawValue ?? 0) * 2
            if scoreA != scoreB { return scoreA > scoreB }
            return (position[a] ?? 0) < (position[b] ?? 0)
        }

        // "NVLink" and "NVLINK" are one term; the first spelling ranked wins.
        var seen = Set<String>()
        var result: [String] = []
        for token in ranked where seen.insert(token.lowercased()).inserted {
            result.append(token)
            if result.count == limit { break }
        }
        return result
    }

    private static func trimmed(_ token: String) -> String {
        let edge = CharacterSet.alphanumerics.inverted
        return token.trimmingCharacters(in: edge)
    }

    private static func shape(of token: String, startsSentence: Bool, isCommonWord: (String) -> Bool) -> Shape? {
        guard (2...24).contains(token.count), let first = token.unicodeScalars.first else { return nil }
        // Links, paths, addresses, times and version strings are not vocabulary.
        guard !token.contains(where: { "/\\@:_=#%&".contains($0) }) else { return nil }
        guard token.filter({ $0 == "." }).count == 0 else { return nil }
        guard token.unicodeScalars.allSatisfy({ $0.isASCII }) else { return nil }
        guard CharacterSet.letters.contains(first) else { return nil }

        let letters = token.filter(\.isLetter)
        let digits = token.filter(\.isNumber).count
        let uppers = letters.filter(\.isUppercase).count
        guard letters.count >= 2 else { return nil }
        // Long runs with many digits are identifiers or hashes.
        guard digits <= 3, !(token.count > 12 && digits >= 3) else { return nil }

        let lower = token.lowercased()
        let pieces = lower.split(separator: "-").map(String.init)
        let allPiecesCommon = pieces.allSatisfy { isCommonWord($0) }

        if digits > 0 { return .mixed }
        if uppers == letters.count {
            // All capitals: an acronym unless it is just a shouted ordinary word (FILE, EDIT).
            guard letters.count <= 8, !allPiecesCommon else { return nil }
            return .acronym
        }
        let innerUppers = token.dropFirst().filter(\.isUppercase).count
        if innerUppers > 0 { return .mixed }
        if first.properties.isUppercase, !startsSentence, !allPiecesCommon, letters.count >= 3 {
            return .name
        }
        return nil
    }
}
