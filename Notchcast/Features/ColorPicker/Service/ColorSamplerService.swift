import AppKit

/// The system loupe: it reads the screen for us, so no Screen Recording permission is asked.
@MainActor
enum ColorSamplerService {
    /// Nil when the reader pressed Esc.
    static func sample() async -> ColorValue? {
        let sampler = NSColorSampler()
        let picked: NSColor? = await withCheckedContinuation { continuation in
            sampler.show { continuation.resume(returning: $0) }
        }
        return picked.flatMap(colorValue)
    }

    /// sRGB, where every notation is defined; a wide-gamut pick clamps to its nearest edge.
    static func colorValue(_ color: NSColor) -> ColorValue? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        return ColorValue(
            red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent,
            alpha: srgb.alphaComponent)
    }
}
