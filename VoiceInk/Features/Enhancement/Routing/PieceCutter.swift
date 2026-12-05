import Foundation

/// Finds quiet points in a running recording so it can be cut into short pieces.
///
/// The bigger speech model is accurate on short audio and unreliable on long audio, so a long
/// dictation is cut at pauses into pieces of 10 to 20 seconds. Audio is 16 kHz, 16-bit, mono PCM.
enum PieceCutter {
    static let bytesPerSecond = 16_000 * 2
    static let minSeconds = 10
    static let maxSeconds = 20
    private static let frameBytes = bytesPerSecond / 20  // 50 ms

    /// The byte offset of the next cut after `start`, or nil until `maxSeconds` of audio follow it.
    /// The cut is the quietest point between `minSeconds` and `maxSeconds` after `start`.
    static func nextCut(in pcm: Data, from start: Int) -> Int? {
        let low = start + minSeconds * bytesPerSecond
        let high = start + maxSeconds * bytesPerSecond
        guard pcm.count >= high + frameBytes else { return nil }

        var levels: [Double] = []
        var offset = low
        while offset + frameBytes <= high {
            levels.append(level(of: pcm, at: offset))
            offset += frameBytes
        }
        guard !levels.isEmpty else { return nil }

        // A pause is several quiet frames in a row, so compare short averages, not single frames.
        var quietest = 0
        var quietestLevel = Double.infinity
        for index in levels.indices {
            let window = levels[max(0, index - 3)...min(levels.count - 1, index + 3)]
            let average = window.reduce(0, +) / Double(window.count)
            if average < quietestLevel {
                quietestLevel = average
                quietest = index
            }
        }
        return low + quietest * frameBytes + frameBytes / 2
    }

    private static func level(of pcm: Data, at offset: Int) -> Double {
        pcm.withUnsafeBytes { raw -> Double in
            var total = 0.0
            var position = offset
            while position + 1 < offset + frameBytes {
                let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: position, as: Int16.self))
                total += Double(abs(Int(sample)))
                position += 2
            }
            return total / Double(frameBytes / 2)
        }
    }

    static func wavFile(pcm: Data) -> Data {
        func le<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var file = Data()
        file.append("RIFF".data(using: .ascii)!)
        file.append(le(UInt32(36 + pcm.count)))
        file.append("WAVEfmt ".data(using: .ascii)!)
        file.append(le(UInt32(16)))
        file.append(le(UInt16(1)))
        file.append(le(UInt16(1)))
        file.append(le(UInt32(16_000)))
        file.append(le(UInt32(bytesPerSecond)))
        file.append(le(UInt16(2)))
        file.append(le(UInt16(16)))
        file.append("data".data(using: .ascii)!)
        file.append(le(UInt32(pcm.count)))
        file.append(pcm)
        return file
    }
}
