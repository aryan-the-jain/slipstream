import Foundation
import NaturalLanguage
import os

/// An immutable vocabulary snapshot for a transcription or enhancement request.
struct RecordingVocabulary: Sendable {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "VocabularyCorrection")

    let terms: [String]
    /// The terms the cleanup model is shown: what is on screen first, then the saved words.
    let promptTerms: [String]

    init(savedTerms: [String] = [], screenNames: [String] = []) {
        func unique(_ values: [String], seen: inout Set<String>) -> [String] {
            values.compactMap { value in
                let term = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                let key = term.precomposedStringWithCanonicalMapping.lowercased()
                guard !term.isEmpty, seen.insert(key).inserted else { return nil }
                return term
            }
        }
        // Saved spellings win collisions and retain priority when providers limit hints.
        var seen = Set<String>()
        let saved = unique(savedTerms, seen: &seen)
        let screen = unique(screenNames, seen: &seen)
        terms = saved + screen
        // A word spelled the same on screen and in the saved list counts as on screen.
        let onScreen = Set(screenNames.map { $0.lowercased() })
        let savedOnScreen = saved.filter { onScreen.contains($0.lowercased()) }
        let savedElsewhere = saved.filter { !onScreen.contains($0.lowercased()) }
        promptTerms = Array((savedOnScreen + screen.prefix(40) + savedElsewhere).prefix(Self.enhancementTermLimit))
    }

    /// The most terms the cleanup model is shown. More than this slows it down.
    static let enhancementTermLimit = 60

    var enhancementSection: String {
        guard !promptTerms.isEmpty else { return "" }
        let entries = promptTerms.map {
            $0.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }.joined(separator: ", ")
        return """
        Known terms (a spelling reference: the speaker's own vocabulary and words on the screen they are looking at):
        <CUSTOM_VOCABULARY>
        \(entries)
        </CUSTOM_VOCABULARY>
        When a word, or a run of spelled-out letters, in the transcript sounds like one of these terms, write that term exactly as listed ("so cam" = SOCAMM, "p c i e six" = PCIe 6, "c excel" = CXL). Never add a term the speaker did not say, and never change a word that is already a normal word used correctly.
        """
    }

    /// Correct the final model output off the main actor using this run's prepared terms.
    func correctTranscription(_ text: String) async throws -> String {
        try Task.checkCancellation()
        guard !terms.isEmpty, !text.isEmpty else { return text }
        // Acronyms of three letters or fewer are left to the cleanup model: matched by sound
        // alone they swallow ordinary words ("I saw" is not ISA).
        let vocabulary = terms.filter { term in
            !(term.count <= 3 && term.allSatisfy { $0.isUppercase || $0.isNumber })
        }
        let correction = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let started = Date()
            let output = PhoneticVocabularyMatcher(vocabulary: vocabulary).correct(text)
            try Task.checkCancellation()
            Self.logger.debug(
                "Phonetic correction changed=\(output != text, privacy: .public) terms=\(vocabulary.count, privacy: .public) elapsed=\(Date().timeIntervalSince(started), format: .fixed(precision: 3), privacy: .public)s"
            )
            return output
        }
        let output = try await withTaskCancellationHandler {
            try await correction.value
        } onCancel: {
            correction.cancel()
        }
        try Task.checkCancellation()
        return output
    }

    /// Uses only the system name tagger; no downloaded model or custom name rules.
    static func screenNames(in text: String, language: String?) -> [String] {
        guard !text.isEmpty else { return [] }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        if let language, !language.isEmpty, language != "auto",
            let code = Locale(identifier: language).language.languageCode?.identifier
        {
            let tagLanguage = NLLanguage(rawValue: code)
            if NLTagger.availableTagSchemes(for: .word, language: tagLanguage).contains(.nameType) {
                tagger.setLanguage(tagLanguage, range: text.startIndex..<text.endIndex)
            }
        }
        var names: [String] = []
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
            options: [.omitWhitespace, .omitPunctuation, .joinNames]
        ) { tag, range in
            guard !Task.isCancelled else { return false }
            if tag == .personalName || tag == .organizationName || tag == .placeName {
                names.append(String(text[range]))
            }
            return true
        }
        // Technical terms first: they are what the speech model gets wrong, and the list is capped.
        let technical = ScreenTermExtractor.terms(in: text, isCommonWord: CommonWords.contains)
        return technical + names
    }
}
