import CoreGraphics
import Foundation
import Vision

/// On-device text and barcode recognition.
///
/// Interactive recognition first tries Vision's accurate recognizer in a short-lived worker process (the app's own
/// executable started with `--recognize-text`) with a time budget. Some macOS releases spend close to a minute
/// compiling the accurate model on first use, block every other text request in that process meanwhile, and fail all
/// accurate requests after the first one. Running the attempt out of process keeps the app responsive: if the worker
/// does not answer within the budget it is terminated, the fast recognizer answers in-process, and the accurate
/// recognizer is skipped for the rest of the session.
public enum TextRecognizer {
    private static let accurateState = AccurateState()

    /// How long interactive recognition waits for the accurate recognizer before using the fast one.
    public static let accurateTimeBudget: TimeInterval = 4

    /// Command-line flag that turns the app executable into a recognition worker.
    public static let workerFlag = "--recognize-text"

    /// Executable used for the accurate worker. The app sets this once at launch, before any recognition.
    /// When nil (tests, other hosts), the accurate recognizer runs in-process.
    nonisolated(unsafe) public static var workerExecutable: URL?

    /// Recognizes text in `image`, returning lines in reading order.
    /// - Parameters:
    ///   - languages: BCP-47 codes; nil or empty enables automatic language detection.
    ///   - fast: uses only the fast recognizer (background indexing).
    public static func recognizeText(in image: CGImage, languages: [String]? = nil, fast: Bool = false) async throws -> String {
        let box = ImageBox(image)
        let state = accurateState
        let worker = workerExecutable
        return try await Task.detached(priority: fast ? .utility : .userInitiated) {
            if !fast, state.isUsable {
                if let worker {
                    if let text = runWorker(worker, arguments: [workerFlag] + (languages ?? []), image: box.image, timeout: accurateTimeBudget) {
                        return text
                    }
                    state.markUnusable()
                    Log.general.notice("Accurate text recognition unavailable or too slow; using the fast recognizer")
                } else {
                    do {
                        return try recognizeInProcess(box.image, languages: languages, fast: false)
                    } catch {
                        state.markUnusable()
                        Log.general.error("Accurate text recognition failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
            return try recognizeInProcess(box.image, languages: languages, fast: true)
        }.value
    }

    /// Runs a recognition worker, returning its output, or nil when it fails or exceeds `timeout` seconds.
    static func runWorker(_ executable: URL, arguments: [String], image: CGImage, timeout: TimeInterval) -> String? {
        guard let png = try? ImageEncoder.encode(image, format: .png, pointScale: 1) else { return nil }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        // Feed the image on another queue so a large PNG cannot deadlock against the output pipe.
        DispatchQueue.global(qos: .userInitiated).async {
            try? input.fileHandleForWriting.write(contentsOf: png)
            try? input.fileHandleForWriting.close()
        }
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Entry point of the worker process: reads a PNG from standard input, writes the recognized text to standard
    /// output and returns the exit code. Arguments after the flag are recognition languages.
    public static func runWorkerMain(arguments: [String]) -> Int32 {
        let languages = Array(arguments.drop { $0 != workerFlag }.dropFirst())
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let loaded = ImageEncoder.load(data: data) else { return 2 }
        do {
            let text = try recognizeInProcess(loaded.image, languages: languages, fast: false)
            FileHandle.standardOutput.write(Data(text.utf8))
            return 0
        } catch {
            return 1
        }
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
