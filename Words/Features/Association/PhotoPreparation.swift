import AppKit
import ImageIO

/// Makes a photograph fit to keep.
///
/// A photo straight off a phone is twelve megapixels of HEIC; a card shows it a
/// few hundred points wide. Anything that is not already a modest JPEG or PNG is
/// redrawn as a JPEG no larger than it will ever be looked at.
nonisolated enum PhotoPreparation {
    static let longestSide: CGFloat = 1600

    static func prepare(_ data: Data) -> (data: Data, fileExtension: String)? {
        let kind = MediaKind.sniff(data)
        if let kind, kind == .jpeg || kind == .png, data.count <= 1_500_000 {
            // A name in the first bytes is a claim too: a file that begins
            // like a PNG and is nothing after it is not kept as one.
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
            else { return nil }
            return (data, kind.fileExtension)
        }

        guard let image = NSImage(data: data),
              let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        let scale = min(1, longestSide / CGFloat(max(source.width, source.height)))
        let width = Int(CGFloat(source.width) * scale)
        let height = Int(CGFloat(source.height) * scale)

        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let resized = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: resized)
        guard let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return nil }
        return (jpeg, "jpg")
    }
}

/// A photo from an address to something ready to keep, none of it on the main
/// thread.
nonisolated enum PhotoLoading {
    static func load(from url: URL) async -> Result<(data: Data, fileExtension: String), PhotoIntake.Refusal> {
        // A file chosen in an open panel or dropped from outside is readable
        // only while access is held.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        switch await PhotoIntake.read(url) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let data):
            return await Task.detached(priority: .userInitiated) {
                guard let prepared = PhotoPreparation.prepare(data) else { return .failure(PhotoIntake.notAPicture) }
                return .success(prepared)
            }.value
        }
    }
}
