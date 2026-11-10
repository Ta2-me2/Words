import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Cuts Wordy's eyeless body out of its green background and measures where the
/// eyes are on the master frame, so code can draw them in the same place.
///
///     ./make-body.sh
///
/// Reads `docs/wordy/master_without_eyes.png` and `docs/wordy/master.png`;
/// writes `docs/wordy/wordy-body.png` (cropped to the body, transparent
/// background, green spill removed) and prints the eye geometry as fractions
/// of the body's box.
@main
struct MakeBody {

    struct Image {
        var width: Int
        var height: Int
        /// RGBA, 8 bits, not premultiplied.
        var pixels: [UInt8]

        init(width: Int, height: Int) {
            self.width = width
            self.height = height
            pixels = [UInt8](repeating: 0, count: width * height * 4)
        }

        init(contentsOf url: URL) throws {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            self.init(width: image.width, height: image.height)
            let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                ) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            if !ok { throw CocoaError(.fileReadCorruptFile) }
            for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        }

        func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
            let i = (y * width + x) * 4
            return (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
        }

        func write(to url: URL) throws {
            // CoreGraphics wants premultiplied alpha for drawing; PNG keeps it straight.
            var premultiplied = pixels
            for i in stride(from: 0, to: premultiplied.count, by: 4) {
                let a = Double(premultiplied[i + 3]) / 255
                for c in 0 ..< 3 { premultiplied[i + c] = UInt8((Double(premultiplied[i + c]) * a).rounded()) }
            }
            let image: CGImage? = premultiplied.withUnsafeMutableBytes { buffer in
                CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )?.makeImage()
            }
            guard let image,
                  let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "../../docs/wordy")
        let body = try Image(contentsOf: folder.appendingPathComponent("master_without_eyes.png"))
        let master = try Image(contentsOf: folder.appendingPathComponent("master.png"))

        // The key is whatever the corners are.
        let key = average(body, points: [(8, 8), (body.width - 9, 8), (8, body.height - 9), (body.width - 9, body.height - 9)])
        let keyGreen = key.1 - max(key.0, key.2)
        print(String(format: "key: %.0f %.0f %.0f (green excess %.0f)", key.0, key.1, key.2, keyGreen))

        // Alpha from how much greener than red and blue a pixel is: the body is
        // pastel blue and pink, so it is never greener than both.
        var cut = Image(width: body.width, height: body.height)
        var minX = body.width, minY = body.height, maxX = 0, maxY = 0
        for y in 0 ..< body.height {
            for x in 0 ..< body.width {
                let (r, g, b) = body.rgb(x, y)
                let excess = g - max(r, b)
                let alpha = 1 - min(max((excess - 0.12 * keyGreen) / (0.62 * keyGreen), 0), 1)
                var colour = (r, g, b)
                if alpha > 0.02 && alpha < 1 {
                    // Take the green back out of an edge pixel: c = a·body + (1 − a)·key.
                    colour = (
                        (r - (1 - alpha) * key.0) / alpha,
                        (g - (1 - alpha) * key.1) / alpha,
                        (b - (1 - alpha) * key.2) / alpha
                    )
                }
                // Whatever green is left is spill.
                colour.1 = min(colour.1, max(colour.0, colour.2) + 6)
                let i = (y * body.width + x) * 4
                cut.pixels[i] = UInt8(min(max(colour.0, 0), 255))
                cut.pixels[i + 1] = UInt8(min(max(colour.1, 0), 255))
                cut.pixels[i + 2] = UInt8(min(max(colour.2, 0), 255))
                cut.pixels[i + 3] = UInt8((alpha * 255).rounded())
                if alpha > 0.5 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        let boxWidth = maxX - minX + 1, boxHeight = maxY - minY + 1
        print("body box in master_without_eyes: x \(minX)…\(maxX), y \(minY)…\(maxY) (\(boxWidth)×\(boxHeight))")

        // Crop with a small margin so the soft edge is kept.
        let margin = 6
        let cropX = max(minX - margin, 0), cropY = max(minY - margin, 0)
        let cropW = min(boxWidth + margin * 2, body.width - cropX), cropH = min(boxHeight + margin * 2, body.height - cropY)
        var cropped = Image(width: cropW, height: cropH)
        for y in 0 ..< cropH {
            for x in 0 ..< cropW {
                let from = ((y + cropY) * body.width + (x + cropX)) * 4
                let to = (y * cropW + x) * 4
                for c in 0 ..< 4 { cropped.pixels[to + c] = cut.pixels[from + c] }
            }
        }
        let output = folder.appendingPathComponent("wordy-body.png")
        try cropped.write(to: output)
        print("\(output.path) — \(cropW)×\(cropH), margin \(margin) px")

        // The same box on the master, to check the two pictures line up.
        var mMinX = master.width, mMinY = master.height, mMaxX = 0, mMaxY = 0
        for y in 0 ..< master.height {
            for x in 0 ..< master.width {
                let (r, g, b) = master.rgb(x, y)
                if g - max(r, b) < 0.5 * keyGreen {
                    mMinX = min(mMinX, x); mMaxX = max(mMaxX, x)
                    mMinY = min(mMinY, y); mMaxY = max(mMaxY, y)
                }
            }
        }
        print("body box in master: x \(mMinX)…\(mMaxX), y \(mMinY)…\(mMaxY)")

        // Eyes on the master: near-white rims and near-black pupils, left and
        // right of the body's middle, ignoring the edge where light is white.
        let midX = (mMinX + mMaxX) / 2
        func box(_ test: ((Double, Double, Double)) -> Bool, left: Bool) -> (Int, Int, Int, Int)? {
            var x0 = Int.max, y0 = Int.max, x1 = Int.min, y1 = Int.min
            let inset = (mMaxX - mMinX) / 8
            for y in (mMinY + inset) ..< (mMaxY - inset) {
                for x in (mMinX + inset) ..< (mMaxX - inset) where (x < midX) == left {
                    if test(master.rgb(x, y)) {
                        x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                    }
                }
            }
            return x0 == Int.max ? nil : (x0, y0, x1, y1)
        }
        let white: ((Double, Double, Double)) -> Bool = { $0.0 > 238 && $0.1 > 238 && $0.2 > 238 }
        let black: ((Double, Double, Double)) -> Bool = { $0.0 + $0.1 + $0.2 < 120 }
        let bw = Double(mMaxX - mMinX + 1), bh = Double(mMaxY - mMinY + 1)
        func fraction(_ b: (Int, Int, Int, Int)) -> String {
            String(format: "centre (%.4f, %.4f) size (%.4f × %.4f)",
                   (Double(b.0 + b.2) / 2 - Double(mMinX)) / bw, (Double(b.1 + b.3) / 2 - Double(mMinY)) / bh,
                   Double(b.2 - b.0 + 1) / bw, Double(b.3 - b.1 + 1) / bh)
        }
        for (name, left) in [("left", true), ("right", false)] {
            if let w = box(white, left: left) { print("\(name) eye white: \(fraction(w))") }
            if let p = box(black, left: left) { print("\(name) pupil:    \(fraction(p))") }
        }
        print(String(format: "body aspect (h / w): %.4f", bh / bw))
    }

    static func average(_ image: Image, points: [(Int, Int)]) -> (Double, Double, Double) {
        var sum = (0.0, 0.0, 0.0)
        var n = 0.0
        for (px, py) in points {
            for y in max(py - 6, 0) ... min(py + 6, image.height - 1) {
                for x in max(px - 6, 0) ... min(px + 6, image.width - 1) {
                    let c = image.rgb(x, y)
                    sum = (sum.0 + c.0, sum.1 + c.1, sum.2 + c.2)
                    n += 1
                }
            }
        }
        return (sum.0 / n, sum.1 / n, sum.2 / n)
    }
}
