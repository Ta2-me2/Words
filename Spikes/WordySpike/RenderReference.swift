import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Renders the intro companion, straight from the app's own sources, into the
/// reference picture Wordy's master frame was made from (docs/WORDY.md §4).
///
///     ./render-reference.sh   # writes into docs/wordy
///
/// One frame of the live companion: Reduce Motion cannot be forced from
/// outside (the environment value is read-only), so breathing and bobbing are
/// wherever the clock has them. Look at the pictures: a frame caught mid-blink
/// is rendered again by running the script again.
@main
struct RenderReference {

    /// The flat key the pictures are made on (#00B140), cut out by make-body.sh.
    static let green = Color(red: 0, green: 177 / 255, blue: 64 / 255)

    /// `.curious` looks slightly down at the text field; this cancels it so the
    /// reference looks straight at the viewer.
    static let restAttention = CGSize(width: 0, height: -0.22)

    @MainActor
    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 2 else {
            print("usage: render-reference <output folder>")
            exit(2)
        }
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let canvas = CGSize(width: 1024, height: 1024)
        for (name, background) in [("ref-rest.png", nil), ("ref-rest-green.png", green)] as [(String, Color?)] {
            let view = ZStack {
                if let background { background }
                CompanionView(mood: .curious, size: 560, attention: restAttention)
            }
            write(view, size: canvas, scale: 1, opaque: background != nil, background: background, name: name, folder: folder)
        }
    }

    @MainActor
    static func write(_ view: some View, size: CGSize, scale: CGFloat, opaque: Bool,
                      background: Color?, name: String, folder: URL) {
        let framed = view
            .frame(width: size.width, height: size.height)

        var image = renderWithImageRenderer(framed, scale: scale, opaque: opaque)
        if image.map({ isEmpty($0, background: background) }) ?? true {
            print("ImageRenderer drew an empty frame for \(name); trying NSHostingView")
            image = renderWithHostingView(framed, size: size, scale: scale)
        }
        guard let image, !isEmpty(image, background: background) else {
            print("could not render \(name)")
            exit(1)
        }
        let url = folder.appendingPathComponent(name)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            print("cannot write \(url.path)")
            exit(1)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            print("cannot write \(url.path)")
            exit(1)
        }
        print("\(url.path) — \(image.width)×\(image.height)")
    }

    @MainActor
    static func renderWithImageRenderer(_ view: some View, scale: CGFloat, opaque: Bool) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = opaque
        return renderer.cgImage
    }

    @MainActor
    static func renderWithHostingView(_ view: some View, size: CGSize, scale: CGFloat) -> CGImage? {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.cgImage
    }

    /// Whether less than 5 % of the picture differs from its background
    /// (from transparency, when there is none).
    static func isEmpty(_ image: CGImage, background: Color?) -> Bool {
        let side = 128
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return true }

        var reference: (Double, Double, Double)?
        if let background, let rgb = NSColor(background).usingColorSpace(.sRGB) {
            reference = (rgb.redComponent * 255, rgb.greenComponent * 255, rgb.blueComponent * 255)
        }
        var different = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            if let (r, g, b) = reference {
                let d = abs(Double(pixels[index]) - r) + abs(Double(pixels[index + 1]) - g) + abs(Double(pixels[index + 2]) - b)
                if d > 30 { different += 1 }
            } else if pixels[index + 3] > 0 {
                different += 1
            }
        }
        return Double(different) / Double(side * side) < 0.05
    }
}
