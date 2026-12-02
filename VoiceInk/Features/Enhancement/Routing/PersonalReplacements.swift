import Foundation

/// The speaker's own list of mishearings: what the speech model writes, and what was meant
/// ("clawed" for Claude). Applied to the transcript before cleanup, whole words only.
///
/// The sound-alike matcher will not swap one real word for another, which is right in
/// general. This list is for the few cases where the speaker knows better.
enum PersonalReplacements {
    static let settingKey = "LocalReplacements"

    static func apply(to text: String, rules: [String: String]) -> String {
        var output = text
        // Longer phrases first, so "cloud code" wins over a rule for "cloud".
        for (heard, written) in rules.sorted(by: { $0.key.count > $1.key.count }) {
            let words = heard.split(whereSeparator: { $0.isWhitespace }).map { NSRegularExpression.escapedPattern(for: String($0)) }
            guard !words.isEmpty, !written.isEmpty else { continue }
            let pattern = #"(?<![\p{L}\p{N}])"# + words.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            output = regex.stringByReplacingMatches(
                in: output, options: [], range: NSRange(output.startIndex..., in: output),
                withTemplate: NSRegularExpression.escapedTemplate(for: written))
        }
        return output
    }

    static func apply(to text: String) -> String {
        guard let rules = UserDefaults.standard.dictionary(forKey: settingKey) as? [String: String], !rules.isEmpty
        else { return text }
        return apply(to: text, rules: rules)
    }
}
