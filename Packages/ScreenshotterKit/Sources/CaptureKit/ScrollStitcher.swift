import CoreGraphics
import Foundation

/// Stitches consecutive frames of a scrolling region into one tall image.
///
/// Every frame is compared with the last accepted frame. Rows that did not change at the top and bottom
/// (sticky headers, toolbars, footers) are detected and kept only once; the vertical offset of the moving band is
/// found with a coarse-to-fine row matching search, and the newly revealed rows are appended.
public final class ScrollStitcher {
    public enum AppendResult: Equatable, Sendable {
        /// The frame was the first one.
        case started
        /// New rows were appended.
        case appended(rows: Int)
        /// The content did not move.
        case unchanged
        /// The content moved too far (or upward) to be matched; the frame was ignored.
        case lostTrack
        /// The maximum output height has been reached.
        case limitReached
    }

    /// Maximum height of the stitched image in pixels.
    public let maximumHeight: Int

    private struct Frame {
        var image: CGImage
        var luma: [UInt8]
        var width: Int
        var height: Int
    }

    private var firstFrame: Frame?
    private var lastFrame: Frame?
    /// Height (in pixels) of rows of the first frame that are kept from its top.
    private var headKeep = 0
    /// Number of fixed rows at the bottom (footer) taken from the most recent frame.
    private var footerHeight = 0
    private var strips: [CGImage] = []
    private var stripsHeight = 0

    public init(maximumHeight: Int = 30_000) {
        self.maximumHeight = maximumHeight
    }

    public var frameCount: Int { firstFrame == nil ? 0 : 1 + strips.count }

    /// Current stitched height in pixels.
    public var stitchedHeight: Int {
        guard let firstFrame else { return 0 }
        if strips.isEmpty { return firstFrame.height }
        return headKeep + stripsHeight + footerHeight
    }

    @discardableResult
    public func append(_ image: CGImage) -> AppendResult {
        guard let luma = Self.luma(of: image) else { return .lostTrack }
        let frame = Frame(image: image, luma: luma, width: image.width, height: image.height)
        guard let previous = lastFrame else {
            firstFrame = frame
            lastFrame = frame
            headKeep = frame.height
            footerHeight = 0
            return .started
        }
        guard previous.width == frame.width, previous.height == frame.height else { return .lostTrack }
        guard stitchedHeight < maximumHeight else { return .limitReached }

        let width = frame.width, height = frame.height
        let (top, bottom) = Self.fixedRows(previous.luma, frame.luma, width: width, height: height)
        if top + bottom >= height { return .unchanged }
        let bandStart = top
        let bandEnd = height - bottom
        let bandHeight = bandEnd - bandStart
        guard bandHeight >= 8 else { return .unchanged }

        guard let offset = Self.findOffset(previous: previous.luma, current: frame.luma, width: width, bandStart: bandStart, bandEnd: bandEnd) else {
            return .lostTrack
        }
        guard offset > 0 else { return .unchanged }

        // Rows newly revealed at the bottom of the moving band.
        let stripRect = CGRect(x: 0, y: bandEnd - offset, width: width, height: offset)
        guard let strip = image.cropping(to: stripRect) else { return .lostTrack }

        if strips.isEmpty {
            // First movement: keep the first frame down to the end of its moving band.
            headKeep = bandEnd
        }
        let allowed = maximumHeight - stitchedHeight
        if offset > allowed {
            guard allowed > 0, let partial = image.cropping(to: CGRect(x: 0, y: bandEnd - offset, width: width, height: allowed)) else {
                return .limitReached
            }
            strips.append(partial)
            stripsHeight += allowed
            footerHeight = bottom
            lastFrame = frame
            return .limitReached
        }
        strips.append(strip)
        stripsHeight += offset
        footerHeight = bottom
        lastFrame = frame
        return .appended(rows: offset)
    }

    /// Builds the stitched image.
    public func makeImage() -> CGImage? {
        guard let firstFrame, let lastFrame else { return nil }
        if strips.isEmpty { return firstFrame.image }
        let width = firstFrame.width
        let total = headKeep + stripsHeight + footerHeight
        let colorSpace = firstFrame.image.colorSpace.flatMap { $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let ctx = CGContext(
                data: nil,
                width: width,
                height: total,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else { return nil }
        ctx.interpolationQuality = .none

        // Bitmap contexts are y-up: convert top-based offsets.
        func draw(_ image: CGImage, top: Int) {
            ctx.draw(image, in: CGRect(x: 0, y: total - top - image.height, width: image.width, height: image.height))
        }
        if let head = firstFrame.image.cropping(to: CGRect(x: 0, y: 0, width: width, height: headKeep)) {
            draw(head, top: 0)
        }
        var cursor = headKeep
        for strip in strips {
            draw(strip, top: cursor)
            cursor += strip.height
        }
        if footerHeight > 0,
            let footer = lastFrame.image.cropping(to: CGRect(x: 0, y: lastFrame.height - footerHeight, width: width, height: footerHeight))
        {
            draw(footer, top: cursor)
        }
        return ctx.makeImage()
    }

    public func reset() {
        firstFrame = nil
        lastFrame = nil
        strips.removeAll()
        stripsHeight = 0
        headKeep = 0
        footerHeight = 0
    }

    // MARK: - Analysis

    /// Converts an image to an 8-bit luma buffer (top row first).
    static func luma(of image: CGImage) -> [UInt8]? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: width * height)
        let ok: Bool = buffer.withUnsafeMutableBytes { raw in
            guard
                let ctx = CGContext(
                    data: raw.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? buffer : nil
    }

    /// Mean absolute difference between row `a` of `lhs` and row `b` of `rhs`, sampling every `step` columns.
    @inline(__always)
    static func rowDifference(_ lhs: UnsafeBufferPointer<UInt8>, _ a: Int, _ rhs: UnsafeBufferPointer<UInt8>, _ b: Int, width: Int, step: Int) -> Int {
        var total = 0
        var count = 0
        var x = 0
        let la = a * width, lb = b * width
        while x < width {
            total += abs(Int(lhs[la + x]) - Int(rhs[lb + x]))
            count += 1
            x += step
        }
        return count > 0 ? total / count : 0
    }

    /// Counts identical rows at the top and bottom of two frames (sticky headers and footers), capped at 40 % each.
    static func fixedRows(_ previous: [UInt8], _ current: [UInt8], width: Int, height: Int) -> (top: Int, bottom: Int) {
        let step = max(1, width / 512)
        let cap = Int(Double(height) * 0.4)
        return previous.withUnsafeBufferPointer { lhs in
            current.withUnsafeBufferPointer { rhs in
                var top = 0
                while top < height, rowDifference(lhs, top, rhs, top, width: width, step: step) <= 1 { top += 1 }
                if top >= height { return (height, 0) }
                var bottom = 0
                while bottom < height - top, rowDifference(lhs, height - 1 - bottom, rhs, height - 1 - bottom, width: width, step: step) <= 1 { bottom += 1 }
                return (min(top, cap), min(bottom, cap))
            }
        }
    }

    /// Finds how many rows the content inside `bandStart..<bandEnd` moved upward between `previous` and `current`.
    /// Returns nil when no convincing match exists.
    static func findOffset(previous: [UInt8], current: [UInt8], width: Int, bandStart: Int, bandEnd: Int) -> Int? {
        let bandHeight = bandEnd - bandStart
        let minimumOverlap = max(6, bandHeight / 6)
        let maxOffset = bandHeight - minimumOverlap
        guard maxOffset >= 1 else { return nil }

        return previous.withUnsafeBufferPointer { prev in
            current.withUnsafeBufferPointer { cur in
                // Cost of offset d: compare current row y with previous row y + d over the overlapping band.
                func cost(_ d: Int, rowStep: Int, columnStep: Int, limit: Int) -> Int {
                    var total = 0
                    var rows = 0
                    var y = bandStart
                    while y + d < bandEnd {
                        total += rowDifference(cur, y, prev, y + d, width: width, step: columnStep)
                        rows += 1
                        if rows > 8, total / rows > limit { return Int.max }
                        y += rowStep
                    }
                    return rows > 0 ? total / rows : Int.max
                }

                // Coarse search over all offsets with sparse sampling.
                let coarseRowStep = max(1, bandHeight / 160)
                let coarseColumnStep = max(1, width / 128)
                var best = (offset: 0, score: Int.max)
                for d in 0...maxOffset {
                    let score = cost(d, rowStep: coarseRowStep, columnStep: coarseColumnStep, limit: best.score == Int.max ? 255 : best.score + 4)
                    if score < best.score { best = (d, score) }
                }
                guard best.score != Int.max else { return nil }

                // Fine search around the coarse candidate with dense sampling.
                let radius = max(2, coarseRowStep * 2)
                let fineColumnStep = max(1, width / 512)
                var fine = (offset: best.offset, score: Int.max)
                for d in max(0, best.offset - radius)...min(maxOffset, best.offset + radius) {
                    let score = cost(d, rowStep: 1, columnStep: fineColumnStep, limit: 255)
                    if score < fine.score || (score == fine.score && d < fine.offset) { fine = (d, score) }
                }
                // A good match differs by only a few luma levels on average.
                guard fine.score <= 10 else { return nil }
                return fine.offset
            }
        }
    }
}
