import Foundation
import os

/// Transcribes a long dictation in short pieces while it is still being spoken.
///
/// Each piece is heard by both speech models. The small one is fast and never invents text on
/// silence, so it acts as the check: the bigger model's text for a piece is used only when it is
/// about as long as what the small model heard. Because pieces are finished during the
/// recording, only the last one is left to do when the recording stops.
@MainActor
final class LivePieceTranscriber {
    private final class AudioBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) { lock.withLock { data.append(chunk) } }
        func snapshot() -> Data { lock.withLock { data } }
    }

    private let buffer = AudioBuffer()
    private let transcribeSmall: @MainActor (URL) async throws -> String
    private let transcribeBig: @MainActor (URL, String) async throws -> String
    private let onSettledText: @MainActor (String) -> Void
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "LivePieces")
    private var task: Task<Void, Never>?
    private var texts: [String] = []
    private var cutByte = 0
    private var bigModelPieces = 0
    private var isFinishing = false
    private var hasFailed = false

    init(
        transcribeSmall: @escaping @MainActor (URL) async throws -> String,
        transcribeBig: @escaping @MainActor (_ audio: URL, _ previousText: String) async throws -> String,
        onSettledText: @escaping @MainActor (String) -> Void = { _ in }
    ) {
        self.transcribeSmall = transcribeSmall
        self.transcribeBig = transcribeBig
        self.onSettledText = onSettledText
    }

    /// Audio callback for the recorder: 16 kHz, 16-bit, mono PCM.
    nonisolated var receive: (Data) -> Void {
        let buffer = self.buffer
        return { buffer.append($0) }
    }

    func start() {
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled, !self.isFinishing, !self.hasFailed else { return }
                let audio = self.buffer.snapshot()
                guard let cut = PieceCutter.nextCut(in: audio, from: self.cutByte) else { continue }
                await self.transcribePiece(audio.subdata(in: self.cutByte..<cut))
                self.cutByte = cut
                if !self.hasFailed { self.onSettledText(self.joined) }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// The whole transcript, or nil when the recording was too short to cut or a piece failed.
    /// `audioURL` is the saved recording; the audio after the last cut is read from it.
    func finish(audioURL: URL) async -> String? {
        isFinishing = true
        await task?.value
        task = nil
        guard !hasFailed, cutByte > 0,
            let file = try? Data(contentsOf: audioURL), file.count > 44
        else { return nil }
        let pcm = file.subdata(in: 44..<file.count)
        guard pcm.count >= cutByte else { return nil }
        if pcm.count - cutByte >= PieceCutter.bytesPerSecond / 2 {
            await transcribePiece(pcm.subdata(in: cutByte..<pcm.count))
        }
        guard !hasFailed else { return nil }
        logger.notice(
            "Pieces done count=\(self.texts.count, privacy: .public) fromBigModel=\(self.bigModelPieces, privacy: .public)")
        let text = joined
        return text.isEmpty ? nil : text
    }

    /// The end of what has been said so far. Given to the bigger model as context, it keeps
    /// capitals and punctuation right when a cut lands in the middle of a sentence.
    private var previousTail: String {
        joined.split(whereSeparator: { $0.isWhitespace }).suffix(40).joined(separator: " ")
    }

    private var joined: String {
        texts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func transcribePiece(_ pcm: Data) async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceink-piece-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let started = Date()
        do {
            try PieceCutter.wavFile(pcm: pcm).write(to: url)
            let small = try await transcribeSmall(url).trimmingCharacters(in: .whitespacesAndNewlines)
            var text = small
            var usedBig = false
            if !small.isEmpty,
                let big = try? await transcribeBig(url, previousTail).trimmingCharacters(in: .whitespacesAndNewlines),
                ShortClipSpeech.accepts(second: big, first: small)
            {
                text = big
                usedBig = true
                bigModelPieces += 1
            }
            texts.append(text)
            logger.notice(
                "Piece \(self.texts.count, privacy: .public) audio=\(Double(pcm.count) / Double(PieceCutter.bytesPerSecond), format: .fixed(precision: 1), privacy: .public)s took=\(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public)s bigModel=\(usedBig, privacy: .public)"
            )
        } catch {
            hasFailed = true
            logger.error("Piece failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
