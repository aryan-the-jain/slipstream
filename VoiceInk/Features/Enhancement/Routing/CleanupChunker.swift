import Foundation

/// Rules for cleaning a dictation in pieces while it is still being spoken.
/// Pure text functions, so they can be checked without the app (`local/test.sh`).
enum CleanupChunker {
    static let targetWords = 45

    private static let correctionCue = try! NSRegularExpression(
        pattern: #"^\W*(actually|no wait|no,? no|sorry|i mean|scrap that|scratch that|wait)\b"#,
        options: [.caseInsensitive])
    private static let listLine = try! NSRegularExpression(pattern: #"^\s*(-|\d+\.)\s"#)
    private static let sentenceEnd = try! NSRegularExpression(pattern: #"[.?!]+["')\]]*(\s+|$)"#)

    // MARK: Cutting

    /// The first chunk that is safe to send for cleanup, and the text left over.
    ///
    /// `pending` is settled transcript that has not been sent yet. A chunk is ready when the
    /// next sentence would push it past `targetWords`. If the cleanup model is idle, a smaller
    /// chunk of at least `minWords` goes out straight away: an idle model is wasted time.
    ///
    /// Unless `lastSentenceComplete`, the last sentence is held back, because the speaker may
    /// still be adding to it.
    static func nextChunk(
        in pending: String,
        targetWords: Int = targetWords,
        minWords: Int? = nil,
        lastSentenceComplete: Bool = false,
        modelIdle: Bool = false
    ) -> (chunk: String, rest: String)? {
        let text = pending as NSString
        var ends = sentenceEnd.matches(in: pending, range: NSRange(location: 0, length: text.length))
            .map { $0.range.location + $0.range.length }
        if lastSentenceComplete {
            if ends.last != text.length, text.length > 0 { ends.append(text.length) }
        } else {
            ends = ends.filter { $0 < text.length }  // something must follow the sentence
        }
        guard !ends.isEmpty else { return nil }

        var start = 0
        var chunkEnd = 0
        var words = 0
        var ready = false
        for end in ends {
            let sentence = text.substring(with: NSRange(location: start, length: end - start))
            let count = wordCount(sentence)
            // Ready once the next finished sentence would not fit. A correction ("no wait")
            // stays with the sentence it corrects, whatever the size.
            if words > 0, words + count > targetWords, !startsWithCorrection(sentence) {
                ready = true
                break
            }
            words += count
            chunkEnd = end
            start = end
        }
        if !ready {
            // Every finished sentence fits. Send them if they fill a chunk, or if the model
            // has nothing to do, as long as what is being said next is not a correction.
            let enough = words >= targetWords || (modelIdle && words >= (minWords ?? targetWords))
            guard enough, !startsWithCorrection(text.substring(from: chunkEnd)) else { return nil }
        }
        let chunk = text.substring(to: chunkEnd).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chunk.isEmpty else { return nil }
        return (chunk, text.substring(from: chunkEnd))
    }

    // MARK: Settled sentences

    static func sentences(_ text: String) -> [String] {
        let source = text as NSString
        var result: [String] = []
        var start = 0
        for match in sentenceEnd.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let end = match.range.location + match.range.length
            result.append(source.substring(with: NSRange(location: start, length: end - start)))
            start = end
        }
        if start < source.length { result.append(source.substring(from: start)) }
        return result.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// The start of the transcript that several passes in a row agree on, in the wording of
    /// the latest pass, cut at a sentence end.
    ///
    /// Passes are compared word by word, not sentence by sentence: the same words can be
    /// punctuated differently from one pass to the next. The final sentence is always left
    /// out, because the speaker may still be adding to it.
    static func agreedText(passes: [String]) -> String {
        guard let latest = passes.last, passes.count > 1 else { return "" }
        let wordLists = passes.map { words(in: $0).map(\.word) }
        var agreedWords = 0
        while wordLists.allSatisfy({ agreedWords < $0.count && $0[agreedWords] == wordLists[0][agreedWords] }) {
            agreedWords += 1
        }

        let source = latest as NSString
        let trimmedLength = (latest.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).length
        let ends = sentenceEnd.matches(in: latest, range: NSRange(location: 0, length: source.length))
            .map { $0.range.location + $0.range.length }
            .filter { $0 < trimmedLength }  // not the end of the last sentence
        for end in ends.reversed() {
            let head = source.substring(to: end)
            if words(in: head).count <= agreedWords {
                return head.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    // MARK: Finding what is left after the sent chunks

    /// The part of `text` that comes after the chunks already sent.
    ///
    /// `text` can differ slightly from what was sent: a later speech pass may change a word,
    /// and the final transcript goes through word replacements. So the split is found by
    /// looking for the last few sent words near where they are expected, allowing a couple
    /// of them to differ. Returns nil when they can't be found; the caller then cleans the
    /// whole transcript in one request.
    static func remainder(of text: String, afterSent sent: String) -> String? {
        let sentWords = words(in: sent).map(\.word)
        let textWords = words(in: text)
        guard !sentWords.isEmpty else { return text }
        let anchor = Array(sentWords.suffix(8))
        let allowedMisses = anchor.count >= 6 ? 2 : 0
        let expected = sentWords.count - 1
        let slack = max(12, sentWords.count / 10)

        var best: (position: Int, misses: Int)?
        let lowest = max(anchor.count - 1, expected - slack)
        let highest = min(textWords.count - 1, expected + slack)
        guard lowest <= highest else { return nil }
        for position in lowest...highest {
            let candidate = textWords[(position - anchor.count + 1)...position].map(\.word)
            let misses = zip(candidate, anchor).filter { $0 != $1 }.count
            // The last sent word itself must match, so the cut lands on the right word.
            guard misses <= allowedMisses, candidate.last == anchor.last else { continue }
            let better =
                best == nil || misses < best!.misses
                || (misses == best!.misses && abs(position - expected) < abs(best!.position - expected))
            if better { best = (position, misses) }
        }
        guard let best else { return nil }
        let tail = text[textWords[best.position].range.upperBound...]
        // Drop the punctuation that closed the last sent sentence.
        return String(tail.drop { ".?!,;:\"')] \n\t".contains($0) })
    }

    // MARK: Joining

    /// A reason the join between two cleaned chunks can't be trusted, or nil.
    static func joinFlag(previousClean: String, nextRaw: String, nextClean: String) -> String? {
        let lastLine = previousClean.split(separator: "\n", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        let firstLine = nextClean.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        if startsWithCorrection(nextRaw) { return "correction cue" }
        if matches(listLine, lastLine), matches(listLine, firstLine) { return "list spans join" }
        let trimmed = previousClean.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = trimmed.last, !".?!:)\"'`".contains(last), !matches(listLine, lastLine) {
            return "unfinished sentence"
        }
        return nil
    }

    static func join(_ pieces: [String]) -> String {
        pieces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    // MARK: Helpers

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    static func startsWithCorrection(_ text: String) -> Bool {
        matches(correctionCue, text)
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// Lowercased letter-and-digit runs with their place in the text.
    private static func words(in text: String) -> [(word: String, range: Range<String.Index>)] {
        var result: [(String, Range<String.Index>)] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let isWordCharacter = text[index].isLetter || text[index].isNumber || text[index] == "'"
            if isWordCharacter, start == nil { start = index }
            if !isWordCharacter, let begin = start {
                result.append((text[begin..<index].lowercased(), begin..<index))
                start = nil
            }
            index = text.index(after: index)
        }
        if let begin = start { result.append((text[begin...].lowercased(), begin..<text.endIndex)) }
        return result
    }
}
