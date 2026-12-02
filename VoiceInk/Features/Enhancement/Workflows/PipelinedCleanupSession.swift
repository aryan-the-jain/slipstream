import Foundation
import os

/// Cleans a dictation in chunks while it is still being spoken, so that only the last chunk
/// is left when the key is released. The idea is a processor pipeline: no chunk gets faster,
/// but the work overlaps with the speaking.
///
/// Chunks go to the model one at a time, in order. Each one is cleaned with no knowledge of
/// its neighbours; `CleanupChunker.joinFlag` checks the joins afterwards.
@MainActor
final class PipelinedCleanupSession {
    struct Result {
        let text: String
        let chunkCount: Int
        let rawFallbacks: Int
        let repairedJoins: Int
    }

    static let settingKey = "PipelinedCleanup"

    private struct Piece {
        let raw: String
        let task: Task<String?, Never>
    }

    private let clean: @MainActor (String) async throws -> String
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "PipelinedCleanup")

    private var pieces: [Piece] = []
    private var lastConfirmed = ""
    private var isBroken = false
    private var isClosed = false
    private var lastSentenceComplete = false
    private var outstanding = 0
    /// Smallest chunk worth sending when the model has nothing else to do.
    private static let minIdleWords = 12

    init(clean: @escaping @MainActor (String) async throws -> String) {
        self.clean = clean
    }

    /// Takes the settled transcript so far (the whole of it, each time).
    /// `sentencesComplete` says the text ends at a finished sentence, so none is held back.
    func feed(confirmed: String, sentencesComplete: Bool = false) {
        guard !isBroken, !isClosed else { return }
        lastConfirmed = confirmed
        lastSentenceComplete = sentencesComplete
        logger.notice("Pipelined settled words=\(CleanupChunker.wordCount(confirmed), privacy: .public)")
        sendReadyChunks()
    }

    /// Cuts and sends whatever is ready. Runs when more text settles and when the model
    /// finishes a chunk, so the model is never left idle with text waiting.
    private func sendReadyChunks() {
        guard !isBroken, !isClosed else { return }
        while true {
            // What is waiting is found by position after the words already sent, because a
            // later pass may have reworded or re-punctuated the part that went out earlier.
            let sent = pieces.map(\.raw).joined(separator: " ")
            guard let waiting = CleanupChunker.remainder(of: lastConfirmed, afterSent: sent) else {
                isBroken = true
                logger.notice("Pipelined cleanup stopped: sent chunks no longer match the transcript")
                return
            }
            guard
                let cut = CleanupChunker.nextChunk(
                    in: waiting,
                    minWords: Self.minIdleWords,
                    lastSentenceComplete: lastSentenceComplete,
                    modelIdle: outstanding == 0)
            else { return }
            enqueue(cut.chunk)
            logger.notice(
                "Pipelined chunk \(self.pieces.count, privacy: .public) sent words=\(CleanupChunker.wordCount(cut.chunk), privacy: .public)"
            )
        }
    }

    /// Cleans whatever is left of `finalText` and returns the joined result.
    /// Returns nil when nothing was sent early or the pieces can't be lined up with the final
    /// transcript; the caller then cleans the whole text in one request, as before.
    func finish(finalText: String) async -> Result? {
        guard !isClosed else { return nil }
        isClosed = true
        guard !pieces.isEmpty, !isBroken else {
            logger.notice(
                "Pipelined cleanup not used: chunks=\(self.pieces.count, privacy: .public) confirmedWords=\(CleanupChunker.wordCount(self.lastConfirmed), privacy: .public) broken=\(self.isBroken, privacy: .public)"
            )
            cancel()
            return nil
        }
        let sent = pieces.map(\.raw).joined(separator: " ")
        guard let rest = CleanupChunker.remainder(of: finalText, afterSent: sent) else {
            logger.notice("Pipelined cleanup dropped: sent chunks not found in the final transcript")
            cancel()
            return nil
        }
        if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            enqueue(rest)
        }

        var raws = pieces.map(\.raw)
        var cleaned: [String] = []
        var rawFallbacks = 0
        for piece in pieces {
            if let output = await piece.task.value, !output.isEmpty {
                cleaned.append(output)
            } else {
                cleaned.append(piece.raw)
                rawFallbacks += 1
            }
        }
        if Task.isCancelled { return nil }

        // A flagged join is repaired by cleaning its two chunks again as one piece.
        var repairedJoins = 0
        var index = 0
        while index < cleaned.count - 1, repairedJoins < 2 {
            guard
                let reason = CleanupChunker.joinFlag(
                    previousClean: cleaned[index], nextRaw: raws[index + 1], nextClean: cleaned[index + 1])
            else {
                index += 1
                continue
            }
            logger.notice("Pipelined join \(index + 1, privacy: .public) repaired reason=\(reason, privacy: .public)")
            let mergedRaw = raws[index] + " " + raws[index + 1]
            let mergedClean = (try? await clean(mergedRaw)) ?? CleanupChunker.join([cleaned[index], cleaned[index + 1]])
            raws.replaceSubrange(index...(index + 1), with: [mergedRaw])
            cleaned.replaceSubrange(index...(index + 1), with: [mergedClean])
            repairedJoins += 1
            index += 1
        }

        return Result(
            text: CleanupChunker.assemble(cleaned: cleaned, raws: raws, finalText: finalText),
            chunkCount: pieces.count,
            rawFallbacks: rawFallbacks,
            repairedJoins: repairedJoins
        )
    }

    func cancel() {
        isClosed = true
        pieces.forEach { $0.task.cancel() }
    }

    private func enqueue(_ raw: String) {
        let previous = pieces.last?.task
        let clean = self.clean
        outstanding += 1
        let task = Task<String?, Never> { @MainActor [weak self] in
            _ = await previous?.value
            let output = Task.isCancelled ? nil : try? await clean(raw)
            self?.outstanding -= 1
            self?.sendReadyChunks()
            return output
        }
        pieces.append(Piece(raw: raw, task: task))
    }
}
