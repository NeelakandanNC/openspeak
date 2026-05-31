import Foundation

/// Decides whether a partial speech-recognition transcript contains the
/// wake phrase "hey sat". Uses normalised Levenshtein distance against
/// a small set of accepted variants so common misrecognitions
/// ("hey said", "hey sad", "hey sat please") still trigger.
public struct WakePhraseMatcher: Sendable {

    public struct Config: Sendable {
        public var acceptedPhrases: [String]
        public var maxNormalisedDistance: Double
        public var windowTrailingTokens: Int

        public init(
            acceptedPhrases: [String] = ["hey sat", "hi sat", "okay sat", "ok sat", "hey saturn"],
            maxNormalisedDistance: Double = 0.34,
            windowTrailingTokens: Int = 4
        ) {
            self.acceptedPhrases = acceptedPhrases
            self.maxNormalisedDistance = maxNormalisedDistance
            self.windowTrailingTokens = windowTrailingTokens
        }
    }

    public let config: Config
    public init(config: Config = Config()) { self.config = config }

    /// Returns the best-matched phrase if the trailing tokens of `text`
    /// are close enough to a wake phrase, else nil.
    public func match(_ text: String) -> String? {
        let normalized = normalize(text)
        let tokens = normalized.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }
        let window = Array(tokens.suffix(config.windowTrailingTokens))

        // Try every 2-token suffix of the window — the wake phrase is
        // two short words, so we only need short candidate spans.
        for start in 0..<window.count {
            for end in start..<window.count {
                let candidate = window[start...end].joined(separator: " ")
                if let phrase = bestMatch(candidate) {
                    return phrase
                }
            }
        }
        return nil
    }

    private func bestMatch(_ candidate: String) -> String? {
        for phrase in config.acceptedPhrases {
            let d = levenshtein(candidate, phrase)
            let norm = Double(d) / Double(max(phrase.count, 1))
            if norm <= config.maxNormalisedDistance {
                return phrase
            }
        }
        return nil
    }

    private func normalize(_ s: String) -> String {
        let lower = s.lowercased()
        let stripped = lower.unicodeScalars.filter {
            CharacterSet.lowercaseLetters.contains($0)
                || CharacterSet.decimalDigits.contains($0)
                || $0 == " "
        }
        return String(String.UnicodeScalarView(stripped))
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func levenshtein(_ a: String, _ b: String) -> Int {
        let ac = Array(a)
        let bc = Array(b)
        if ac.isEmpty { return bc.count }
        if bc.isEmpty { return ac.count }
        var prev = Array(0...bc.count)
        var curr = [Int](repeating: 0, count: bc.count + 1)
        for i in 1...ac.count {
            curr[0] = i
            for j in 1...bc.count {
                let cost = ac[i-1] == bc[j-1] ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j-1] + 1,
                    prev[j-1] + cost
                )
            }
            swap(&prev, &curr)
        }
        return prev[bc.count]
    }
}
