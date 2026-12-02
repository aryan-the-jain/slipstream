import Foundation
import os

/// Ordinary English words, used to tell a technical term from a plain word.
enum CommonWords {
    private static let words: Set<String> = {
        guard let text = try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8) else { return [] }
        var set = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            // Entries that start with a capital are proper names, which are not "common".
            guard let first = line.unicodeScalars.first, CharacterSet.lowercaseLetters.contains(first) else { continue }
            set.insert(String(line))
        }
        return set
    }()

    static func contains(_ word: String) -> Bool {
        if words.contains(word) { return true }
        // Plurals and simple endings are missing from the system list.
        for suffix in ["s", "es", "ed", "ing", "d"] where word.hasSuffix(suffix) {
            if words.contains(String(word.dropLast(suffix.count))) { return true }
        }
        return false
    }
}

/// Terms seen on screen in the last few minutes. A two-second dictation ends before the
/// screen has been read, so it uses what the previous dictations saw.
enum ScreenTermCache {
    private static let lifetime: TimeInterval = 10 * 60
    private static let maxTerms = 60
    private static let state = OSAllocatedUnfairLock(initialState: [(term: String, seen: Date)]())

    static func remember(_ terms: [String]) {
        guard !terms.isEmpty else { return }
        let now = Date()
        state.withLock { entries in
            let fresh = Set(terms.map { $0.lowercased() })
            entries.removeAll { fresh.contains($0.term.lowercased()) || now.timeIntervalSince($0.seen) > lifetime }
            entries.insert(contentsOf: terms.map { ($0, now) }, at: 0)
            if entries.count > maxTerms { entries.removeLast(entries.count - maxTerms) }
        }
    }

    static func recent() -> [String] {
        let now = Date()
        return state.withLock { entries in
            entries.filter { now.timeIntervalSince($0.seen) <= lifetime }.map(\.term)
        }
    }
}

/// Reads the screen and refreshes `ScreenTermCache`. One reading runs at a time, and it runs
/// to the end even if the dictation that started it has already finished, so that the next
/// dictation has the terms.
@MainActor
enum ScreenTermReader {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ScreenTerms")
    private static var inFlight: Task<Void, Never>?

    static func refresh(language: String?) async {
        if let inFlight {
            await inFlight.value
            return
        }
        let task = Task.detached(priority: .userInitiated) {
            let started = Date()
            guard let text = await ScreenCaptureService.captureAllDisplaysText() else {
                logger.notice("Screen terms: nothing read from the screen")
                return
            }
            let terms = RecordingVocabulary.screenNames(in: text, language: language)
            ScreenTermCache.remember(terms)
            logger.notice(
                "Screen terms read=\(terms.count, privacy: .public) chars=\(text.count, privacy: .public) elapsed=\(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public)s"
            )
        }
        inFlight = task
        await task.value
        inFlight = nil
    }
}
