import Foundation

/// The notations a parsed colour can be rewritten as. See docs/features/clipboard.md#colours.
enum ColorFormat: String, CaseIterable, Hashable, Sendable {
    // Spelled out: Color Picker persists the raw value as its copy-format preference.
    case hex = "hex"
    case hexWithAlpha = "hex-alpha"
    case hexLowercase = "hex-lowercase"
    case hexNoPrefix = "hex-no-prefix"
    case rgb = "rgb"
    case rgbPercent = "rgb-percent"
    case rgba = "rgba"
    case rgbaPercent = "rgba-percent"
    case hsl = "hsl"
    case hslWithAlpha = "hsl-alpha"
    case hsla = "hsla"
    case hsv = "hsv"
    case oklch = "oklch"
    case lch = "lch"
    case displayP3 = "display-p3"

    /// The clipboard's and the launcher card's rows; the rest are Color Picker's.
    static let clipboardFormats: [ColorFormat] = [
        .hex, .hexWithAlpha, .rgba, .hsl, .hslWithAlpha, .oklch
    ]

    var title: String {
        switch self {
        case .hex: return String(localized: "Hex")
        case .hexWithAlpha: return String(localized: "Hex with Alpha")
        case .hexLowercase: return String(localized: "Hex Lowercase")
        case .hexNoPrefix: return String(localized: "Hex without #")
        case .rgb: return "RGB"
        case .rgbPercent: return "RGB %"
        case .rgba: return "RGBA"
        case .rgbaPercent: return "RGBA %"
        case .hsl: return "HSL"
        case .hslWithAlpha: return String(localized: "HSL with Alpha")
        case .hsla: return "HSLA"
        case .hsv: return "HSV"
        case .oklch: return "Oklch"
        case .lch: return "LCH"
        case .displayP3: return "Display P3"
        }
    }

    func string(for color: ColorValue) -> String {
        switch self {
        case .hex: return ColorDigits.hex(color, includingAlpha: false)
        case .hexWithAlpha: return ColorDigits.hex(color, includingAlpha: true)
        case .hexLowercase:
            return ColorDigits.hex(color, includingAlpha: color.hasAlpha).lowercased()
        case .hexNoPrefix:
            return String(ColorDigits.hex(color, includingAlpha: color.hasAlpha).dropFirst())
        case .rgb:
            return "rgb(\(ColorDigits.channel(color.red)) \(ColorDigits.channel(color.green)) "
                + "\(ColorDigits.channel(color.blue))\(ColorDigits.slashAlpha(color)))"
        case .rgbPercent:
            return "rgb(\(ColorDigits.percent(color.red)) \(ColorDigits.percent(color.green)) "
                + "\(ColorDigits.percent(color.blue))\(ColorDigits.slashAlpha(color)))"
        case .rgba:
            return "rgba(\(ColorDigits.channel(color.red)), \(ColorDigits.channel(color.green)), "
                + "\(ColorDigits.channel(color.blue)), \(ColorDigits.decimal(color.alpha)))"
        case .rgbaPercent:
            return "rgba(\(ColorDigits.percent(color.red)), \(ColorDigits.percent(color.green)), "
                + "\(ColorDigits.percent(color.blue)), \(ColorDigits.decimal(color.alpha)))"
        case .hsl, .hslWithAlpha:
            let hsl = color.hsl
            let alpha = carriesAlpha ? ", \(ColorDigits.decimal(color.alpha))" : ""
            return "hsl(\(ColorDigits.angle(hsl.hue)), \(ColorDigits.percent(hsl.saturation)), "
                + "\(ColorDigits.percent(hsl.lightness))\(alpha))"
        case .hsla:
            let hsl = color.hsl
            return "hsla(\(ColorDigits.number(hsl.hue)), \(ColorDigits.percent(hsl.saturation)), "
                + "\(ColorDigits.percent(hsl.lightness)), \(ColorDigits.decimal(color.alpha)))"
        case .hsv:
            let hsv = color.hsv
            let body =
                "\(ColorDigits.number(hsv.hue)), \(ColorDigits.percent(hsv.saturation)), "
                + ColorDigits.percent(hsv.value)
            return color.hasAlpha
                ? "hsva(\(body), \(ColorDigits.decimal(color.alpha)))" : "hsv(\(body))"
        case .oklch:
            let oklch = color.oklch
            // Oklab's axes run to about ±0.4, so a tenth would state most colours as zero.
            return "oklch(\(ColorDigits.percent(oklch.l)) \(ColorDigits.decimal(oklch.c)) "
                + "\(ColorDigits.angle(oklch.h))\(ColorDigits.slashAlpha(color)))"
        case .lch:
            let lch = color.lch
            return "lch(\(ColorDigits.fixed(lch.l, places: 2))% \(ColorDigits.fixed(lch.c, places: 2)) "
                + "\(ColorDigits.fixed(lch.h, places: 2))\(ColorDigits.slashAlpha(color)))"
        case .displayP3:
            let p3 = color.displayP3
            return "color(display-p3 \(ColorDigits.fixed(p3.red, places: 4)) "
                + "\(ColorDigits.fixed(p3.green, places: 4)) \(ColorDigits.fixed(p3.blue, places: 4))"
                + "\(ColorDigits.slashAlpha(color)))"
        }
    }

    /// An alpha-bearing row only where there is alpha, so no opaque duplicate is ever offered.
    static func offered(for color: ColorValue) -> [ColorFormat] {
        clipboardFormats.filter { color.hasAlpha || !$0.carriesAlpha }
    }

    /// What the card states and ↵ copies: the shortest notation that keeps the colour whole.
    static func primary(for color: ColorValue) -> ColorFormat {
        color.hasAlpha ? .hexWithAlpha : .hex
    }

    private var carriesAlpha: Bool {
        switch self {
        // The CSS4 spellings state alpha only when there is any, so they are never duplicates.
        case .hexWithAlpha, .hslWithAlpha: return true
        default: return false
        }
    }
}

/// The digits a notation is spelled in — private, because writing a colour is this file's business.
private enum ColorDigits {
    static func hex(_ color: ColorValue, includingAlpha: Bool) -> String {
        let channels = [color.red, color.green, color.blue] + (includingAlpha ? [color.alpha] : [])
        return "#" + channels.map { String(format: "%02X", channel($0)) }.joined()
    }

    static func channel(_ value: Double) -> Int { integer(value * 255) }

    /// Trailing zeros dropped, so an exact channel reads `1` rather than `1.000`.
    static func decimal(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = (value * 1000).rounded() / 1000
        return rounded == rounded.rounded()
            ? String(integer(rounded)) : String(format: "%g", rounded)
    }

    /// One decimal, dropped when exact: whole percents cost up to 5/255 on the way back.
    static func percent(_ value: Double) -> String { number(value * 100) + "%" }

    /// An angle carries its unit, the way CSS Color 4 writes every hue.
    static func angle(_ value: Double) -> String { number(value) + "deg" }

    static func slashAlpha(_ color: ColorValue) -> String {
        color.hasAlpha ? " / " + decimal(color.alpha) : ""
    }

    static func number(_ value: Double) -> String { fixed(value, places: 1) }

    /// Up to `places` decimals with trailing zeros dropped, so `0.5000` reads `0.5`.
    static func fixed(_ value: Double, places: Int) -> String {
        guard value.isFinite else { return "0" }
        let scale = pow(10, Double(places))
        let rounded = (value * scale).rounded() / scale
        guard rounded != rounded.rounded() else { return String(integer(rounded)) }
        var text = String(format: "%.\(places)f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// One funnel, because `Int(_:)` traps on a non-finite Double and every notation ends in one.
    private static func integer(_ value: Double) -> Int {
        value.isFinite ? Int(value.rounded()) : 0
    }
}
