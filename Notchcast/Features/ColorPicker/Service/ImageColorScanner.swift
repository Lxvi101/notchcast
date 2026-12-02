import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Reads the image the reader selected in Finder and hands its pixels to `DominantColors`.
enum ImageColorScanner {
    enum Failure: LocalizedError {
        case noSelection
        case notAnImage(String)

        var errorDescription: String? {
            switch self {
            case .noSelection: return String(localized: "Select an image in Finder first")
            case .notAnImage(let name):
                return String(localized: "\(name) isn't an image Notchcast can read")
            }
        }
    }

    /// Small enough to count in milliseconds, large enough that a detail's colour survives.
    private static let sampleSide = 256

    /// Finder answers over Apple Events, so the first use asks for Automation permission.
    @MainActor
    static func selectedImage() throws -> URL {
        let script = """
            tell application "Finder" to set chosen to (get selection as alias list)
            if (count of chosen) is 0 then return ""
            return POSIX path of (item 1 of chosen)
            """
        var error: NSDictionary?
        let path = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue ?? ""
        guard error == nil, !path.isEmpty else { throw Failure.noSelection }
        let url = URL(filePath: path)
        guard (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.conforms(to: .image)
            == true
        else { throw Failure.notAnImage(url.lastPathComponent) }
        return url
    }

    /// Decoded straight to a thumbnail, so a 50-megapixel photo never lands in memory whole.
    @concurrent
    static func dominantColors(at url: URL) async throws -> [DominantColors.Swatch] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: sampleSide,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let pixels = rgba(image)
        else { throw Failure.notAnImage(url.lastPathComponent) }
        try Task.checkCancellation()
        return DominantColors.extract(rgba: pixels)
    }

    /// Drawn into sRGB so every image's channels mean the same thing, then un-premultiplied.
    private static func rgba(_ image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Int(pixels[offset + 3])
            guard alpha > 0, alpha < 255 else { continue }
            for channel in 0..<3 {
                pixels[offset + channel] = UInt8(min(Int(pixels[offset + channel]) * 255 / alpha, 255))
            }
        }
        return pixels
    }
}
