import Foundation

// Replays a recorded dictation through the real pipelined-cleanup code, at the speed it was
// spoken, and reports how long you would have waited after letting go of the key.
// Run with local/experiments/replay.sh <recording.wav>

setvbuf(stdout, nil, _IONBF, 0)
let arguments = CommandLine.arguments
guard arguments.count >= 4 else {
    print("usage: replay <recording.wav> <cleanup-prompt.txt> <fluidaudiocli>")
    exit(2)
}
let recordingURL = URL(fileURLWithPath: arguments[1])
let prompt = try String(contentsOfFile: arguments[2], encoding: .utf8)
let speechTool = arguments[3]
let model = "qwen3:4b-instruct-2507-q4_K_M"
let began = Date()
func clock() -> String { String(format: "%6.1fs", Date().timeIntervalSince(began)) }

func transcribe(_ url: URL) async throws -> String {
    try await Task.detached {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("replay-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: out) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: speechTool)
        process.arguments = ["transcribe", url.path, "--model-version", "v2", "--output-json", out.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: out)) as? [String: Any]
        return (json?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }.value
}

/// One request to the cleanup model, with the app's fast path and drift guard around it.
func clean(_ text: String) async throws -> String {
    if EnhancementFastPath.canSkipModel(text) { return text }
    var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 30
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": model, "system": prompt, "prompt": "\n<TRANSCRIPT>\n\(text)\n</TRANSCRIPT>",
        "stream": false, "think": false, "options": ["temperature": 0.3],
    ])
    let started = Date()
    let (data, _) = try await URLSession.shared.data(for: request)
    let reply = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["response"] as? String ?? ""
    let output = reply.trimmingCharacters(in: .whitespacesAndNewlines)
    let drift = EnhancementDriftGuard.driftReason(raw: text, cleaned: output)
    print("\(clock())   cleaned \(CleanupChunker.wordCount(text)) words in \(String(format: "%.1f", Date().timeIntervalSince(started)))s\(drift.map { ", rejected: \($0)" } ?? "")")
    guard drift == nil else { return text }
    switch EnhancementNumberGuard.check(raw: text, cleaned: output) {
    case .unchanged: return output
    case .repaired(let repaired, let sentences):
        print("\(clock())   number guard restored \(sentences) sentence(s)")
        return repaired
    case .unrepairable:
        print("\(clock())   number guard fell back to the spoken words")
        return text
    }
}

// Read the recording: 16 kHz, 16-bit, mono, as VoiceInk writes it.
let file = try Data(contentsOf: recordingURL)
guard let marker = file.range(of: Data("data".utf8)) else { fatalError("no data chunk") }
let pcm = file.subdata(in: (marker.upperBound + 4)..<file.count)
let seconds = Double(pcm.count) / 32_000
print("recording: \(String(format: "%.0f", seconds))s")

let session = PipelinedCleanupSession(clean: { try await clean($0) })
var settledWords = 0
let feeder = LiveTranscriptFeeder(
    transcribe: { try await transcribe($0) },
    onSettledText: { text in
        settledWords = CleanupChunker.wordCount(text)
        print("\(clock()) settled \(settledWords) words")
        session.feed(confirmed: text, sentencesComplete: true)
    })
feeder.start()

// Play the audio in at the speed it was spoken (REPLAY_SPEED=2 plays it twice as fast).
let speed = Double(ProcessInfo.processInfo.environment["REPLAY_SPEED"] ?? "") ?? 1
let receive = feeder.receive
let step = 3_200  // 0.1 s
var offset = 0
while offset < pcm.count {
    let end = min(offset + step, pcm.count)
    receive(pcm.subdata(in: offset..<end))
    offset = end
    try await Task.sleep(nanoseconds: UInt64(100_000_000 / speed))
}

// Key released.
feeder.stop()
let released = Date()
print("\(clock()) key released")
// The app splits the final transcript into paragraphs before cleanup; do the same here.
let finalText = ParagraphFormatter.format(try await transcribe(recordingURL))
let transcribed = Date()
let result = await session.finish(finalText: finalText)
let wait = Date().timeIntervalSince(released)
print("final transcript: \(CleanupChunker.wordCount(finalText)) words, speech pass \(String(format: "%.1f", transcribed.timeIntervalSince(released)))s")
if let result {
    print("PIPELINED: chunks=\(result.chunkCount) rawFallbacks=\(result.rawFallbacks) repairedJoins=\(result.repairedJoins) wait=\(String(format: "%.1f", wait))s")
    print("--- output ---\n\(result.text)\n")
} else {
    print("NOT PIPELINED (fell back to one request)")
}
let single = Date()
let whole = try await clean(finalText)
print("ONE REQUEST: \(String(format: "%.1f", Date().timeIntervalSince(single)))s for the whole transcript")
if arguments.contains("--show-single") { print("--- one-request output ---\n\(whole)\n") }
print("--- final transcript ---\n\(finalText)")
