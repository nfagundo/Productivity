import Foundation

/// A date written on its own at the start of a line, such as "Tue, March 3" or
/// "3/4/26: slept badly". A date inside a sentence is not a header.
nonisolated struct DateHeader: Equatable {
    enum Doubt: String, Equatable {
        case yearAssumed = "No year was written, so this is the most recent match."
        case dayMonthOrder = "Day and month could be swapped."
    }

    var date: Date
    var doubts: [Doubt]
    /// Text on the same line after the date, which belongs to the entry.
    var remainder: String

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func parse(_ line: String, reference: Date, calendar: Calendar = .current,
                      monthFirst: Bool = localeIsMonthFirst) -> DateHeader? {
        let month = #"(?<month>jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?"#
        let day = #"(?<day>\d{1,2})(?:st|nd|rd|th)?"#
        // Two digits after the day are a year unless they look like a time.
        let year = #"(?:,?\s+(?<year>\d{4}|'?\d{2})(?!\d|:|\s*[ap]\.?m))?"#
        let weekday = #"^\s*(?:(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?\b[.,]?\s+)?"#
        let patterns = [
            weekday + month + #"\s*"# + day + #"\b"# + year,
            weekday + day + #"\s+(?:of\s+)?"# + month + #"(?![a-z])"# + year,
            weekday + #"(?<year>\d{4})-(?<month>\d{1,2})-(?<day>\d{1,2})\b"#,
            weekday + #"(?<a>\d{1,2})\s?([/.\-])\s?(?<b>\d{1,2})\s?\2\s?(?<year>\d{4}|\d{2})\b"#,
            weekday + #"(?<a>\d{1,2})/(?<b>\d{1,2})\b(?!/)"#,
        ]

        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let end = Range(match.range, in: line)?.upperBound,
                  let remainder = entryText(after: line[end...])
            else { continue }

            func group(_ name: String) -> String? {
                guard pattern.contains("<\(name)>"),
                      let range = Range(match.range(withName: name), in: line) else { return nil }
                return String(line[range])
            }

            var doubts: [Doubt] = []
            var dayValue: Int?
            var monthValue: Int?
            if let first = group("a").flatMap({ Int($0) }), let second = group("b").flatMap({ Int($0) }) {
                (monthValue, dayValue) = monthFirst ? (first, second) : (second, first)
                if first <= 12, second <= 12 {
                    if first != second { doubts.append(.dayMonthOrder) }
                } else if let m = monthValue, m > 12 {
                    swap(&monthValue, &dayValue)
                }
            } else {
                dayValue = group("day").flatMap { Int($0) }
                monthValue = group("month").flatMap { text in
                    Int(text) ?? months.firstIndex(of: String(text.lowercased().prefix(3))).map { $0 + 1 }
                }
            }
            guard let d = dayValue, let m = monthValue else { continue }

            if let written = group("year").flatMap({ Int($0.filter(\.isNumber)) }) {
                guard let date = makeDate(written < 100 ? 2000 + written : written, m, d, calendar) else { continue }
                return DateHeader(date: date, doubts: doubts, remainder: remainder)
            }
            // Journals describe the past, so pick the latest match that isn't in
            // the future. Eight years back is enough to reach a February 29.
            let thisYear = calendar.component(.year, from: reference)
            let candidates = (0...8).lazy.compactMap { makeDate(thisYear - $0, m, d, calendar) }
            guard let date = candidates.first(where: { $0 <= reference }) else { continue }
            return DateHeader(date: date, doubts: doubts + [.yearAssumed], remainder: remainder)
        }
        return nil
    }

    static var localeIsMonthFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d"
        guard let m = format.firstIndex(of: "M"), let d = format.firstIndex(of: "d") else { return true }
        return m < d
    }

    /// Returns what follows the date, or nil if the line reads like a sentence.
    private static func entryText(after rest: Substring) -> String? {
        let text = rest.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return "" }
        if text.range(of: #"^(?:at\s+)?\d{1,2}(?::\d{2})?\s*(?:[ap]\.?m\.?)?$"#,
                      options: [.regularExpression, .caseInsensitive]) != nil { return text }
        guard let first = text.first, ":-–—.|".contains(first) else { return nil }
        return String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    private static func makeDate(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
        let parts = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: parts),
              calendar.dateComponents([.year, .month, .day], from: date) == parts else { return nil }
        return date
    }
}

nonisolated struct ScannedBlock: Identifiable, Equatable {
    var id = UUID()
    /// Nil when no date was found, which the review screen must make obvious.
    var detectedDate: Date?
    var doubts: [DateHeader.Doubt] = []
    var recognizedText: String

    /// Splits a page into blocks, starting a new one at each date header.
    static func split(_ lines: [String], reference: Date, calendar: Calendar = .current,
                      monthFirst: Bool = DateHeader.localeIsMonthFirst) -> [ScannedBlock] {
        var blocks: [ScannedBlock] = []
        var current = ScannedBlock(recognizedText: "")
        var body: [String] = []

        func finish() {
            current.recognizedText = body.joined(separator: "\n")
            if current.detectedDate != nil || !body.isEmpty { blocks.append(current) }
            body = []
        }
        for line in lines {
            if let header = DateHeader.parse(line, reference: reference, calendar: calendar, monthFirst: monthFirst) {
                finish()
                current = ScannedBlock(detectedDate: header.date, doubts: header.doubts, recognizedText: "")
                if !header.remainder.isEmpty { body.append(header.remainder) }
            } else {
                body.append(line)
            }
        }
        finish()
        return blocks
    }
}
