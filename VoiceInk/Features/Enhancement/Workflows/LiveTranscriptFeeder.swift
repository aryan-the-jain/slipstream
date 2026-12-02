import Foundation
import os

/// Works out, while a recording is still running, which sentences are already settled.
///
/// Every 1.5 seconds it transcribes the audio so far with the normal (non-streaming) speech
/// model, the same one that produces the final transcript. Text counts as settled once
/// three passes in a row agree on it, word for word, and more speech has followed it. On real recordings the
/// settled text was always a prefix of the final transcript, and a pass over 3.5 minutes of
/// audio took under a second.
@MainActor
final class LiveTranscriptFeeder {
    private final class AudioBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) { lock.withLock { data.append(chunk) } }
        func snapshot() -> Data { lock.withLock { data } }
    }

    private static let bytesPerSecond = 16_000 * 2  // 16 kHz, 16-bit, mono
    private static let firstPassSeconds = 4
    private static let longestSeconds = 15 * 60

    private let buffer = AudioBuffer()
    private let interval: TimeInterval
    private let transcribe: @MainActor (URL) async throws -> String
    private let onSettledText: @MainActor (String) -> Void
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "PipelinedCleanup")
    private var task: Task<Void, Never>?

    init(
        interval: TimeInterval = 1.5,
        transcribe: @escaping @MainActor (URL) async throws -> String,
        onSettledText: @escaping @MainActor (String) -> Void
    ) {
        self.interval = interval
        self.transcribe = transcribe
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
            var passes: [String] = []
            var settledWords = 0
            var lastByteCount = 0
            while !Task.isCancelled {
                guard let self else { return }
                try? await Task.sleep(nanoseconds: UInt64(self.interval * 1_000_000_000))
                if Task.isCancelled { return }

                let audio = self.buffer.snapshot()
                let seconds = audio.count / Self.bytesPerSecond
                guard seconds >= Self.firstPassSeconds, seconds <= Self.longestSeconds,
                    audio.count - lastByteCount >= Self.bytesPerSecond * 2
                else { continue }
                lastByteCount = audio.count

                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("voiceink-live-\(UUID().uuidString).wav")
                defer { try? FileManager.default.removeItem(at: url) }
                let started = Date()
                guard (try? Self.wavFile(pcm: audio).write(to: url)) != nil,
                    let text = try? await self.transcribe(url),
                    !Task.isCancelled
                else { continue }

                // Three passes in a row must agree: the newest words of a pass are the ones
                // most likely to change once more audio follows them.
                passes = Array((passes + [text]).suffix(3))
                let agreed = passes.count == 3 ? CleanupChunker.agreedText(passes: passes) : ""
                let agreedWords = CleanupChunker.wordCount(agreed)
                self.logger.notice(
                    "Live pass audio=\(seconds, privacy: .public)s took=\(Date().timeIntervalSince(started), format: .fixed(precision: 2), privacy: .public)s heard=\(CleanupChunker.wordCount(text), privacy: .public) settled=\(agreedWords, privacy: .public)"
                )
                if agreedWords > settledWords {
                    settledWords = agreedWords
                    self.onSettledText(agreed)
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private static func wavFile(pcm: Data) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var file = Data()
        file.append("RIFF".data(using: .ascii)!)
        file.append(le(UInt32(36 + pcm.count)))
        file.append("WAVEfmt ".data(using: .ascii)!)
        file.append(le(UInt32(16)))  // format chunk size
        file.append(le(UInt16(1)))  // PCM
        file.append(le(UInt16(1)))  // mono
        file.append(le(UInt32(16_000)))
        file.append(le(UInt32(bytesPerSecond)))
        file.append(le(UInt16(2)))  // block align
        file.append(le(UInt16(16)))  // bits per sample
        file.append("data".data(using: .ascii)!)
        file.append(le(UInt32(pcm.count)))
        file.append(pcm)
        return file
    }
}
