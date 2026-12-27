import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Productivity

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    return calendar
}()

private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    calendar.date(from: DateComponents(year: y, month: m, day: d))!
}

private let reference = day(2026, 12, 24)

private func parse(_ line: String, monthFirst: Bool = true) -> DateHeader? {
    DateHeader.parse(line, reference: reference, calendar: calendar, monthFirst: monthFirst)
}

struct DateHeaderTests {
    @Test(arguments: [
        "March 3, 2026", "Mar 3 2026", "Tuesday, March 3rd, 2026", "3 March 2026",
        "3rd of March 2026", "2026-03-03", "Tues. 3/3/26", "3.3.2026", "March 3 '26",
    ])
    func readsFullDates(_ line: String) {
        #expect(parse(line) == DateHeader(date: day(2026, 3, 3), doubts: [], remainder: ""))
    }

    @Test(arguments: [
        "Meet Sam on March 3", "March 3 was a hard day", "May I ask", "1/2 cup of flour",
        "March 45, 2026", "Feb 30 2026", "12 marches", "Mon", "",
    ])
    func ignoresOtherLines(_ line: String) {
        #expect(parse(line) == nil)
    }

    @Test func missingYearIsMostRecentPastDate() {
        #expect(parse("Dec 24") == DateHeader(date: day(2026, 12, 24), doubts: [.yearAssumed], remainder: ""))
        #expect(parse("Dec 25") == DateHeader(date: day(2025, 12, 25), doubts: [.yearAssumed], remainder: ""))
        #expect(parse("Feb 29")?.date == day(2024, 2, 29))
    }

    @Test func flagsAmbiguousOrder() {
        #expect(parse("3/4/26") == DateHeader(date: day(2026, 3, 4), doubts: [.dayMonthOrder], remainder: ""))
        #expect(parse("3/4/26", monthFirst: false)?.date == day(2026, 4, 3))
        #expect(parse("25/3/26") == DateHeader(date: day(2026, 3, 25), doubts: [], remainder: ""))
    }

    @Test func keepsTextAfterTheDate() {
        #expect(parse("3/3/26: slept badly")?.remainder == "slept badly")
        #expect(parse("Dec 24 10:30 pm")?.remainder == "10:30 pm")
        #expect(parse("Dec 24 10:30 pm")?.date == day(2026, 12, 24))
        #expect(parse("Dec 24 10 am")?.date == day(2026, 12, 24))
    }
}

struct SplitTests {
    @Test func startsABlockAtEachDate() {
        let blocks = ScannedBlock.split(
            ["loose thought", "March 3, 2026", "Ran 5k", "Call Sam on March 9", "March 4, 2026 - tired"],
            reference: reference, calendar: calendar, monthFirst: true)
        #expect(blocks.map(\.detectedDate) == [nil, day(2026, 3, 3), day(2026, 3, 4)])
        #expect(blocks.map(\.recognizedText) == ["loose thought", "Ran 5k\nCall Sam on March 9", "tired"])
    }

    @Test func emptyPageHasNoBlocks() {
        #expect(ScannedBlock.split([], reference: reference).isEmpty)
    }

    @Test func joinsFragmentsOnTheSameLine() {
        func fragment(_ text: String, x: Double, y: Double) -> PageReader.Fragment {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.3, height: 0.05))
        }
        #expect(PageReader.lines(from: [
            fragment("second", x: 0.1, y: 0.70), fragment("world", x: 0.5, y: 0.81), fragment("hello", x: 0.1, y: 0.80),
        ]) == ["hello world", "second"])
    }

    @Test func measuresCorrections() {
        #expect(ScanTrial.errorRate(recognized: "same", corrected: "same") == 0)
        #expect(ScanTrial.errorRate(recognized: "kitten", corrected: "sitting") == 3.0 / 7)
        #expect(ScanTrial.errorRate(recognized: "", corrected: "abc") == 1)
        #expect(ScanTrial.errorRate(recognized: "abc", corrected: "") == 1)
    }
}

/// Runs real text recognition on a drawn page. A handwriting-style font is far
/// tidier than real writing, so this checks the wiring and not the accuracy.
struct PageReaderTests {
    @Test func readsADrawnPageIntoDatedBlocks() async throws {
        let image = try drawPage(["March 3, 2026", "Finished the garden plan", "March 4, 2026", "Call the dentist"])
        let lines = try await PageReader.lines(in: image)
        let blocks = ScannedBlock.split(lines, reference: reference, calendar: calendar, monthFirst: true)
        #expect(blocks.map(\.detectedDate) == [day(2026, 3, 3), day(2026, 3, 4)])
        #expect(blocks.map(\.recognizedText) == ["Finished the garden plan", "Call the dentist"])
    }

    private func drawPage(_ lines: [String]) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 1200, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
        let font = CTFontCreateWithName("Noteworthy-Light" as CFString, 64, nil)
        for (index, line) in lines.enumerated() {
            let text = NSAttributedString(string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            context.textPosition = CGPoint(x: 80, y: 740 - index * 160)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
