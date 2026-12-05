// Replay a recording through the long-dictation path: cut at pauses, hear each piece with both
// speech models, keep the bigger model's text only when the small model agrees on its length.
//   pieces recording.wav /path/to/fluidaudiocli /path/to/ggml-whisper-model.bin
import Foundation

func run(_ tool: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [tool] + arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

let arguments = CommandLine.arguments
guard arguments.count == 4, let file = try? Data(contentsOf: URL(fileURLWithPath: arguments[1])) else {
    print("usage: pieces recording.wav fluidaudiocli whisper-model.bin")
    exit(1)
}
let pcm = file.subdata(in: 44..<file.count)
var cuts = [0]
while let cut = PieceCutter.nextCut(in: pcm, from: cuts.last!) { cuts.append(cut) }
cuts.append(pcm.count)

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
var texts: [String] = []
for (index, (start, end)) in zip(cuts, cuts.dropFirst()).enumerated() where end - start >= PieceCutter.bytesPerSecond / 2 {
    let wav = folder.appendingPathComponent("piece\(index).wav")
    let json = folder.appendingPathComponent("piece\(index).json")
    try? PieceCutter.wavFile(pcm: pcm.subdata(in: start..<end)).write(to: wav)
    _ = run(arguments[2], ["transcribe", wav.path, "--model-version", "v2", "--output-json", json.path])
    let object = (try? JSONSerialization.jsonObject(with: Data(contentsOf: json))) as? [String: Any]
    let small = ((object?["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    // The bigger model gets the speaker's terms and the end of the previous piece as context.
    let terms = ProcessInfo.processInfo.environment["WHISPER_PROMPT"] ?? ""
    let tail = texts.joined(separator: " ").split(separator: " ").suffix(40).joined(separator: " ")
    let big = run("whisper-cli", ["-m", arguments[3], "-f", wav.path, "-nt", "-np", "-l", "en", "--prompt", terms + " " + tail])
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let useBig = !small.isEmpty && ShortClipSpeech.accepts(second: big, first: small)
    let seconds = Double(end - start) / Double(PieceCutter.bytesPerSecond)
    print(String(format: "[%.0fs %@] ", seconds, useBig ? "big" : "small") + (useBig ? big : small))
    if !useBig { print("        big said: \(big)") }
    texts.append(useBig ? big : small)
}
print("\n" + texts.filter { !$0.isEmpty }.joined(separator: " "))
