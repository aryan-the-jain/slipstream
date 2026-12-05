import Foundation

/// Short dictations get a second listen from a bigger speech model.
///
/// The small model is fast and steady on long recordings but mishears single words. The bigger
/// model hears words better and punctuates on its own, but on long or silent audio it can invent
/// or drop text. So it is only used for short clips, and only when its text is about as long as
/// what the small model heard.
enum ShortClipSpeech {
    static let modelKey = "ShortClipWhisperModel"
    static let maxSecondsKey = "ShortClipMaxSeconds"

    static var modelName: String? {
        let name = UserDefaults.standard.string(forKey: modelKey) ?? ""
        return name.isEmpty ? nil : name
    }

    static var maxSeconds: Double {
        let value = UserDefaults.standard.double(forKey: maxSecondsKey)
        return value > 0 ? value : 30
    }

    /// The second model drops fillers, so its text may be shorter. Much shorter or much longer
    /// means it dropped or invented speech.
    static func accepts(second: String, first: String) -> Bool {
        let firstCount = wordCount(first)
        let secondCount = wordCount(second)
        guard firstCount > 0, secondCount > 0 else { return false }
        let low = Double(firstCount) * 0.6 - 1
        let high = Double(firstCount) * 1.4 + 2
        return Double(secondCount) >= low && Double(secondCount) <= high
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }
}
