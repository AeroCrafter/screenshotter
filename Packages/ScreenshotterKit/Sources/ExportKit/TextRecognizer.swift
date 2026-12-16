import CoreGraphics
import Foundation
import Vision

/// On-device text and barcode recognition.
///
/// The accurate recognizer is tried first. Some macOS releases fail every accurate request after the first one in a
/// process with a Neural Engine error (`e5rtError`, surfaced as `CRImageReaderError`); those failures return
/// immediately, so recognition then falls back to the fast recognizer instead of reporting an error. After such a
/// failure the accurate recognizer is skipped for the rest of the session.
public enum TextRecognizer {
    private static let accurateState = AccurateState()

    /// Recognizes text in `image`, returning lines in reading order.
    /// - Parameters:
    ///   - languages: BCP-47 codes; nil or empty enables automatic language detection.
    ///   - fast: uses only the fast recognizer (background indexing).
    public static func recognizeText(in image: CGImage, languages: [String]? = nil, fast: Bool = false) async throws -> String {
        let box = ImageBox(image)
        let state = accurateState
        return try await Task.detached(priority: fast ? .utility : .userInitiated) {
            if !fast, state.isUsable {
                do {
                    return try recognizeInProcess(box.image, languages: languages, fast: false)
                } catch {
                    state.markUnusable()
                    Log.general.error("Accurate text recognition failed, using the fast recognizer: \(error.localizedDescription, privacy: .public)")
                }
            }
            return try recognizeInProcess(box.image, languages: languages, fast: true)
        }.value
    }

    /// Runs Vision text recognition in the current process.
    static func recognizeInProcess(_ image: CGImage, languages: [String]?, fast: Bool) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = true
        if let languages, !languages.isEmpty {
            request.recognitionLanguages = languages
            request.automaticallyDetectsLanguage = false
        } else {
            request.automaticallyDetectsLanguage = true
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        let fragments = observations.compactMap { observation -> TextFragment? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return TextFragment(text: candidate.string, box: observation.boundingBox)
        }
        return assemble(fragments)
    }

    /// Languages supported by the accurate recognizer on this system.
    public static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }

    /// Decodes QR codes and barcodes in `image`.
    public static func detectBarcodes(in image: CGImage) async throws -> [String] {
        let box = ImageBox(image)
        return try await Task.detached(priority: .userInitiated) {
            let request = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: box.image, options: [:])
            try handler.perform([request])
            var seen = Set<String>()
            return (request.results ?? []).compactMap { $0.payloadStringValue }.filter { seen.insert($0).inserted }
        }.value
    }

    struct TextFragment {
        var text: String
        /// Normalized Vision coordinates (origin bottom-left).
        var box: CGRect
    }

    /// Groups fragments into lines (overlapping vertical ranges) and orders them top-to-bottom, left-to-right.
    static func assemble(_ fragments: [TextFragment]) -> String {
        let sorted = fragments.sorted { $0.box.midY > $1.box.midY }
        var lines: [[TextFragment]] = []
        for fragment in sorted {
            if let index = lines.lastIndex(where: { line in
                guard let reference = line.first else { return false }
                let overlap = min(reference.box.maxY, fragment.box.maxY) - max(reference.box.minY, fragment.box.minY)
                return overlap > min(reference.box.height, fragment.box.height) * 0.5
            }) {
                lines[index].append(fragment)
            } else {
                lines.append([fragment])
            }
        }
        return
            lines
            .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
            .joined(separator: "\n")
    }
}

/// Remembers whether the accurate recognizer works in this process.
final class AccurateState: @unchecked Sendable {
    private let lock = NSLock()
    private var usable = true

    var isUsable: Bool { lock.withLock { usable } }
    func markUnusable() { lock.withLock { usable = false } }
}

/// Moves a CGImage across concurrency domains (CGImage is immutable and thread-safe).
public struct ImageBox: @unchecked Sendable {
    public let image: CGImage
    public init(_ image: CGImage) { self.image = image }
}
