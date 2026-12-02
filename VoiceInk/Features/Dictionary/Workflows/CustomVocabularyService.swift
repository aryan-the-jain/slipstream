import Foundation
import SwiftData

@MainActor
final class CustomVocabularyService {
    static let shared = CustomVocabularyService()

    static let personalTermsKey = "LocalVocabularyTerms"

    private init() {}

    func loadSavedVocabulary(from context: ModelContext) -> RecordingVocabulary {
        let descriptor = FetchDescriptor<VocabularyWord>(sortBy: [SortDescriptor(\VocabularyWord.word)])
        let words = (try? context.fetch(descriptor)) ?? []
        // The local build can also carry a personal term list, written by local/apply-settings.py.
        let personal = UserDefaults.standard.stringArray(forKey: Self.personalTermsKey) ?? []
        return RecordingVocabulary(savedTerms: words.map(\.word) + personal)
    }
}
