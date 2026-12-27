import Foundation

/// How well one page was read, measured from the corrections made to it.
nonisolated struct ScanTrial: Codable, Identifiable, Sendable {
    /// Typing speed used for comparison: 40 words a minute, 5 characters a word.
    static let typedCharactersPerSecond = 40.0 * 5 / 60

    var id = UUID()
    var date = Date.now
    var characters: Int
    var errorRate: Double
    var reviewSeconds: Double
    var blocks: Int
    var datesCorrect: Int

    var retypeSeconds: Double { Double(characters) / Self.typedCharactersPerSecond }
    var beatTyping: Bool { reviewSeconds < retypeSeconds }

    /// Edits needed to turn the recognized text into the corrected text, as a
    /// share of the corrected length.
    static func errorRate(recognized: String, corrected: String) -> Double {
        let a = Array(recognized), b = Array(corrected)
        if a == b { return 0 }
        guard !b.isEmpty else { return 1 }
        guard !a.isEmpty else { return 1 }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                row[j] = a[i - 1] == b[j - 1]
                    ? previous[j - 1]
                    : 1 + min(previous[j - 1], previous[j], row[j - 1])
            }
            previous = row
        }
        return Double(previous[b.count]) / Double(b.count)
    }
}
