import Foundation

extension ColorFormat {
    /// What the copy-format preference offers and Convert Color lists, in that order.
    static let pickerFormats: [ColorFormat] = [
        .hex, .hexLowercase, .hexNoPrefix, .rgb, .rgbPercent, .rgba, .rgbaPercent, .hsl, .hsla, .hsv,
        .oklch, .lch, .displayP3
    ]

    /// Plain hex is the one picker notation that drops alpha, so a translucent colour keeps it.
    func keepingAlpha(of color: ColorValue) -> ColorFormat {
        self == .hex && color.hasAlpha ? .hexWithAlpha : self
    }
}
