import AppKit
import Foundation
import os

struct RecordingContextSnapshot {
    var capturedAt = Date()
    var selectedText: String?
    var clipboardText: String?
    var screenText: String?
}

@MainActor
final class RecordingContextSnapshotStore {
    private(set) var snapshot = RecordingContextSnapshot()
    let vocabularyPreparation: RecordingVocabularyPreparation

    init(savedVocabulary: RecordingVocabulary) {
        vocabularyPreparation = RecordingVocabularyPreparation(savedVocabulary: savedVocabulary)
    }

    func updateClipboardText(_ text: String?) {
        snapshot.clipboardText = Self.normalized(text)
    }

    func updateScreenText(_ text: String?) {
        snapshot.screenText = Self.normalized(text)
    }

    private static func normalized(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

@MainActor
enum RecordingContextCaptureService {
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ScreenTerms")

    static func startCapture(
        into store: RecordingContextSnapshotStore,
        language: String?
    ) -> [Task<Void, Never>] {
        let screenCapture = Task { @MainActor in
            guard CGPreflightScreenCaptureAccess(), !Task.isCancelled else {
                logger.notice("Screen terms unavailable: no screen recording permission")
                return
            }
            // The reading carries on if this dictation ends first; the next one then has the terms.
            await ScreenTermReader.refresh(language: language)
            guard !Task.isCancelled else { return }
            store.vocabularyPreparation.adoptCachedScreenTerms()
        }
        return [screenCapture]
    }
}
