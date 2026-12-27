import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads text from a page image entirely on this device.
nonisolated enum PageReader {
    struct Fragment {
        var text: String
        /// Normalized, with the origin at the bottom left, as Vision reports it.
        var box: CGRect
    }

    @concurrent
    static func lines(in image: Data) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let results = try await request.perform(on: image, orientation: orientation(of: image))
        return lines(from: results.compactMap { result in
            result.topCandidates(1).first.map {
                Fragment(text: $0.string, box: result.boundingBox.cgRect)
            }
        })
    }

    /// Joins fragments that sit on the same written line, top to bottom.
    static func lines(from fragments: [Fragment]) -> [String] {
        var rows: [[Fragment]] = []
        for fragment in fragments.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let anchor = rows.last?.first,
               abs(anchor.box.midY - fragment.box.midY) < min(anchor.box.height, fragment.box.height) / 2 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }
    }

    private static func orientation(of image: Data) -> CGImagePropertyOrientation {
        guard let source = CGImageSourceCreateWithData(image as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let raw = properties[kCGImagePropertyOrientation] as? UInt32 else { return .up }
        return CGImagePropertyOrientation(rawValue: raw) ?? .up
    }
}
